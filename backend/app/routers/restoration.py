"""FastAPI router for LaMa PyTorch CPU Stone Chariot Image Restoration."""
from __future__ import annotations

import io
import time
import uuid
from pathlib import Path
from typing import Any, Dict, List, Optional

import numpy as np
from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from PIL import Image

from ..config import Settings, get_settings
from ..services import history_db
from ..services.restoration import LamaRestoration
from ..services.image_validation import validate_upload

router = APIRouter(tags=["restoration"])

# Cached singleton instance so the LaMa model is loaded once and reused efficiently
_RESTORER_INSTANCE: Optional[LamaRestoration] = None


def _get_restorer() -> LamaRestoration:
    global _RESTORER_INSTANCE
    if _RESTORER_INSTANCE is None:
        _RESTORER_INSTANCE = LamaRestoration()
        _RESTORER_INSTANCE.load()
    return _RESTORER_INSTANCE


@router.post(
    "/restore",
    summary="Restore damaged Stone Chariot image using pretrained LaMa PyTorch CPU model",
    responses={
        400: {"description": "Invalid image, empty mask, or dimension mismatch"},
        500: {"description": "Inference failure"},
    },
)
async def restore_image(
    request: Request,
    image: UploadFile = File(..., description="Original Stone Chariot photograph"),
    mask: UploadFile = File(..., description="Binary damage mask (white 255 = inpaint, black 0 = keep)"),
    description: Optional[str] = Form(None),
    settings: Settings = Depends(get_settings),
) -> Dict[str, Any]:
    # 1. Validate uploads
    validated_img = await validate_upload(image, settings.max_upload_bytes, settings.max_image_pixels)
    validated_mask = await validate_upload(mask, settings.max_upload_bytes, settings.max_image_pixels)

    orig_pil = validated_img.image.convert("RGB")
    mask_pil = validated_mask.image.convert("L")

    # 2. Check dimension match
    if orig_pil.size != mask_pil.size:
        raise HTTPException(
            status_code=400,
            detail=(
                f"Image dimensions ({orig_pil.width}x{orig_pil.height}) and mask dimensions "
                f"({mask_pil.width}x{mask_pil.height}) do not match."
            ),
        )

    # 3. Check mask usability (must contain inpainting region)
    mask_arr = np.asarray(mask_pil)
    if not np.any(mask_arr > 128):
        raise HTTPException(
            status_code=400,
            detail="The damage mask is empty. White pixels (value 255) must indicate the region to restore.",
        )

    # 4. Load & Reuse LaMa model singleton
    try:
        restorer = _get_restorer()
    except Exception as exc:
        raise HTTPException(
            status_code=500, detail=f"Failed to load LaMa restoration model: {exc}"
        ) from None

    # 5. Run CPU Inference
    try:
        restored_pil, duration = restorer.inpaint(orig_pil, mask_pil)
    except Exception as exc:
        raise HTTPException(
            status_code=500, detail=f"LaMa image restoration failed: {exc}"
        ) from None

    # 6. Save images separately without modifying originals
    restoration_uid = uuid.uuid4().hex[:12]
    out_dir = settings.static_dir / "images" / "restorations" / restoration_uid
    out_dir.mkdir(parents=True, exist_ok=True)

    orig_path = out_dir / "original.jpg"
    mask_path = out_dir / "mask.png"
    restored_path = out_dir / "restored.jpg"

    orig_pil.save(orig_path, quality=95)
    mask_pil.save(mask_path)
    restored_pil.save(restored_path, quality=95)

    base_url = str(request.base_url).rstrip("/")
    orig_url = f"{base_url}/static/images/restorations/{restoration_uid}/original.jpg"
    mask_url = f"{base_url}/static/images/restorations/{restoration_uid}/mask.png"
    restored_url = f"{base_url}/static/images/restorations/{restoration_uid}/restored.jpg"

    # 7. Save restoration record to SQLite database
    record = history_db.add_restoration_record(
        original_filename=image.filename or "original.jpg",
        original_image_path=str(orig_path),
        mask_image_path=str(mask_path),
        restored_image_path=str(restored_path),
        original_image_url=orig_url,
        mask_image_url=mask_url,
        restored_image_url=restored_url,
        processing_time_seconds=duration,
        restoration_method="LaMa (Large Mask Inpainting) - PyTorch CPU",
        description=description or "Stone Chariot AI Image Restoration",
    )

    return {
        "status": "success",
        "id": record["id"],
        "timestamp": record["timestamp"],
        "original_filename": record["original_filename"],
        "original_image_url": orig_url,
        "mask_image_url": mask_url,
        "restored_image_url": restored_url,
        "restoration_method": record["restoration_method"],
        "processing_time_seconds": record["processing_time_seconds"],
        "description": record["description"],
    }


@router.get(
    "/restorations",
    summary="Get all persistent AI image restoration history records",
)
def get_restorations(limit: int = 50) -> List[Dict[str, Any]]:
    return history_db.get_restoration_history(limit=limit)


@router.get(
    "/restorations/{record_id}",
    summary="Get a single AI image restoration record by ID",
    responses={404: {"description": "Record not found"}},
)
def get_restoration_detail(record_id: int) -> Dict[str, Any]:
    record = history_db.get_restoration_by_id(record_id)
    if not record:
        raise HTTPException(
            status_code=404, detail=f"Restoration record '{record_id}' was not found."
        )
    return record
