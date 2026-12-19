"""Isolated LaMa (Large Mask Inpainting) PyTorch CPU Restoration Service.

Uses the official TorchScript Big-LaMa checkpoint (FFC Architecture) for CPU inference.
"""
from __future__ import annotations

import os
import time
import urllib.request
from pathlib import Path
from typing import Optional, Tuple

import cv2
import numpy as np
import torch
from PIL import Image

BACKEND_DIR = Path(__file__).resolve().parent.parent.parent
MODEL_PATH = BACKEND_DIR / "ai_models" / "big-lama.pt"
MODEL_URL = "https://github.com/enesmsahin/simple-lama-inpainting/releases/download/v0.1.0/big-lama.pt"


def download_lama_model_if_missing(model_path: Path = MODEL_PATH, url: str = MODEL_URL) -> Path:
    """Downloads big-lama.pt TorchScript model if not already present on disk."""
    if model_path.is_file() and model_path.stat().st_size > 100_000_000:
        return model_path

    model_path.parent.mkdir(parents=True, exist_ok=True)
    print(f"[LaMa Setup] Downloading pretrained Big-LaMa checkpoint to {model_path}...")
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req) as resp, open(model_path, "wb") as f:
        length = int(resp.headers.get("Content-Length", 0))
        downloaded = 0
        block_size = 1024 * 1024  # 1 MB blocks
        while True:
            buffer = resp.read(block_size)
            if not buffer:
                break
            f.write(buffer)
            downloaded += len(buffer)
            if length > 0:
                pct = (downloaded / length) * 100
                print(f"[LaMa Download] {downloaded / (1024*1024):.1f} MB / {length / (1024*1024):.1f} MB ({pct:.1f}%)", end="\r")
    print(f"\n[LaMa Setup] Download completed successfully ({model_path.stat().st_size} bytes).")
    return model_path


def _ceil_modulo(x: int, mod: int = 8) -> int:
    return x if x % mod == 0 else (x // mod + 1) * mod


def _pad_to_modulo(arr: np.ndarray, mod: int = 8) -> np.ndarray:
    """Pads (C, H, W) numpy array so height and width are divisible by 8."""
    _, h, w = arr.shape
    out_h = _ceil_modulo(h, mod)
    out_w = _ceil_modulo(w, mod)
    return np.pad(
        arr,
        ((0, 0), (0, out_h - h), (0, out_w - w)),
        mode="symmetric",
    )


class LamaRestoration:
    """LaMa PyTorch CPU Inpainting Model Loader and Inferrer."""

    def __init__(self, model_path: Optional[Path] = None) -> None:
        self.model_path = model_path or MODEL_PATH
        self.device = torch.device("cpu")
        self._model = None
        self._load_time_sec = 0.0

    def load(self) -> None:
        """Loads the TorchScript JIT Big-LaMa model onto CPU."""
        if self._model is not None:
            return

        t0 = time.time()
        model_file = download_lama_model_if_missing(self.model_path)
        self._model = torch.jit.load(str(model_file), map_location=self.device)
        self._model.eval()
        self._load_time_sec = time.time() - t0

    @property
    def is_loaded(self) -> bool:
        return self._model is not None

    def inpaint(
        self, image: Image.Image, mask: Image.Image
    ) -> Tuple[Image.Image, float]:
        """Runs LaMa inpainting on a PIL Image with a binary PIL Mask.

        Args:
            image: PIL Image (RGB)
            mask: PIL Image (L mode, 255 = region to restore, 0 = keep)

        Returns:
            Tuple of (restored_pil_image, inference_duration_sec)
        """
        self.load()

        orig_w, orig_h = image.size

        # Convert PIL -> float32 CHW numpy array in [0.0, 1.0]
        img_np = np.array(image.convert("RGB")).transpose((2, 0, 1)).astype(np.float32) / 255.0
        mask_np = np.array(mask.convert("L")).astype(np.float32) / 255.0
        mask_np = mask_np[np.newaxis, ...]  # (1, H, W)

        # Pad height and width to multiple of 8 for Fast Fourier Convolutions
        img_padded = _pad_to_modulo(img_np, 8)
        mask_padded = _pad_to_modulo(mask_np, 8)

        # Create PyTorch Tensors
        img_tensor = torch.from_numpy(img_padded).unsqueeze(0).to(self.device)
        mask_tensor = torch.from_numpy(mask_padded).unsqueeze(0).to(self.device)
        mask_tensor = (mask_tensor > 0.5).float()

        # Execute CPU Inference
        t0 = time.time()
        with torch.inference_mode():
            out_tensor = self._model(img_tensor, mask_tensor)
            out_np = out_tensor[0].permute(1, 2, 0).detach().cpu().numpy()
            out_np = np.clip(out_np * 255.0, 0, 255).astype(np.uint8)

        duration = time.time() - t0

        # Unpad back to original dimensions
        out_np = out_np[:orig_h, :orig_w, :]
        restored_img = Image.fromarray(out_np)

        return restored_img, duration
