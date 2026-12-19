"""FastAPI router for persistent user scan history."""
from __future__ import annotations

from typing import Any, Dict, List

from fastapi import APIRouter
from ..services import history_db

router = APIRouter(tags=["history"])


@router.get(
    "/history",
    summary="Get persistent scan history in reverse chronological order",
)
def get_history(limit: int = 50) -> List[Dict[str, Any]]:
    return history_db.get_scan_history(limit=limit)


@router.delete(
    "/history",
    summary="Clear all persistent scan records from database",
)
def clear_history() -> Dict[str, Any]:
    count = history_db.clear_scan_history()
    return {"status": "success", "message": f"Cleared {count} scan records.", "deleted_count": count}
