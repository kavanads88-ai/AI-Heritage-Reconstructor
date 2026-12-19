"""Persistent SQLite database service for user scan history and AI restoration history."""
from __future__ import annotations

import datetime
import sqlite3
from pathlib import Path
from typing import Any, Dict, List, Optional

DB_PATH = Path(__file__).resolve().parent.parent.parent / "history.db"


def _get_connection() -> sqlite3.Connection:
    conn = sqlite3.connect(str(DB_PATH))
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    """Initializes SQLite schema for scan history and restoration history."""
    with _get_connection() as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS scan_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                timestamp TEXT NOT NULL,
                filename TEXT NOT NULL,
                prediction TEXT NOT NULL,
                confidence_score REAL NOT NULL,
                confidence_percentage TEXT NOT NULL,
                is_valid_monument INTEGER NOT NULL,
                damage_area_percent REAL DEFAULT 0.0,
                regions_found INTEGER DEFAULT 0,
                disclaimer TEXT,
                thumbnail_b64 TEXT
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS restoration_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                timestamp TEXT NOT NULL,
                original_filename TEXT NOT NULL,
                original_image_path TEXT NOT NULL,
                mask_image_path TEXT NOT NULL,
                restored_image_path TEXT NOT NULL,
                original_image_url TEXT NOT NULL,
                mask_image_url TEXT NOT NULL,
                restored_image_url TEXT NOT NULL,
                restoration_method TEXT NOT NULL,
                processing_time_seconds REAL NOT NULL,
                description TEXT
            )
            """
        )
        conn.commit()


def add_scan_record(
    filename: str,
    prediction: str,
    confidence_score: float,
    confidence_percentage: str,
    is_valid_monument: bool,
    damage_area_percent: float = 0.0,
    regions_found: int = 0,
    disclaimer: Optional[str] = None,
    thumbnail_b64: Optional[str] = None,
) -> Dict[str, Any]:
    """Saves a scan result into SQLite history database."""
    init_db()
    now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
    with _get_connection() as conn:
        cursor = conn.execute(
            """
            INSERT INTO scan_history (
                timestamp, filename, prediction, confidence_score,
                confidence_percentage, is_valid_monument,
                damage_area_percent, regions_found, disclaimer, thumbnail_b64
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                now_iso,
                filename,
                prediction,
                float(confidence_score),
                confidence_percentage,
                1 if is_valid_monument else 0,
                float(damage_area_percent),
                int(regions_found),
                disclaimer or "Visual indicator only - not a structural engineering assessment.",
                thumbnail_b64,
            ),
        )
        conn.commit()
        record_id = cursor.lastrowid

    return {
        "id": record_id,
        "timestamp": now_iso,
        "filename": filename,
        "prediction": prediction,
        "confidence_score": confidence_score,
        "confidence_percentage": confidence_percentage,
        "is_valid_monument": is_valid_monument,
        "damage_area_percent": damage_area_percent,
        "regions_found": regions_found,
        "disclaimer": disclaimer,
    }


def get_scan_history(limit: int = 50) -> List[Dict[str, Any]]:
    """Retrieves previous scan attempts in reverse chronological order."""
    init_db()
    with _get_connection() as conn:
        rows = conn.execute(
            "SELECT * FROM scan_history ORDER BY id DESC LIMIT ?", (limit,)
        ).fetchall()

    return [
        {
            "id": row["id"],
            "timestamp": row["timestamp"],
            "filename": row["filename"],
            "prediction": row["prediction"],
            "confidence_score": row["confidence_score"],
            "confidence_percentage": row["confidence_percentage"],
            "is_valid_monument": bool(row["is_valid_monument"]),
            "damage_area_percent": row["damage_area_percent"],
            "regions_found": row["regions_found"],
            "disclaimer": row["disclaimer"],
            "thumbnail_b64": row["thumbnail_b64"],
        }
        for row in rows
    ]


def clear_scan_history() -> int:
    """Deletes all persistent scan history records."""
    init_db()
    with _get_connection() as conn:
        cursor = conn.execute("DELETE FROM scan_history")
        conn.commit()
        return cursor.rowcount


# --- Restoration History Operations ---

def add_restoration_record(
    original_filename: str,
    original_image_path: str,
    mask_image_path: str,
    restored_image_path: str,
    original_image_url: str,
    mask_image_url: str,
    restored_image_url: str,
    processing_time_seconds: float,
    restoration_method: str = "LaMa (Large Mask Inpainting) - PyTorch CPU",
    description: Optional[str] = None,
) -> Dict[str, Any]:
    """Saves an AI restoration record into SQLite database."""
    init_db()
    now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
    with _get_connection() as conn:
        cursor = conn.execute(
            """
            INSERT INTO restoration_history (
                timestamp, original_filename, original_image_path,
                mask_image_path, restored_image_path, original_image_url,
                mask_image_url, restored_image_url, restoration_method,
                processing_time_seconds, description
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                now_iso,
                original_filename,
                original_image_path,
                mask_image_path,
                restored_image_path,
                original_image_url,
                mask_image_url,
                restored_image_url,
                restoration_method,
                float(processing_time_seconds),
                description or "Stone Chariot image restoration via LaMa PyTorch CPU",
            ),
        )
        conn.commit()
        record_id = cursor.lastrowid

    return {
        "id": record_id,
        "timestamp": now_iso,
        "original_filename": original_filename,
        "original_image_path": original_image_path,
        "mask_image_path": mask_image_path,
        "restored_image_path": restored_image_path,
        "original_image_url": original_image_url,
        "mask_image_url": mask_image_url,
        "restored_image_url": restored_image_url,
        "restoration_method": restoration_method,
        "processing_time_seconds": round(processing_time_seconds, 3),
        "description": description or "Stone Chariot image restoration via LaMa PyTorch CPU",
    }


def get_restoration_history(limit: int = 50) -> List[Dict[str, Any]]:
    """Retrieves all previous restoration records in reverse chronological order."""
    init_db()
    with _get_connection() as conn:
        rows = conn.execute(
            "SELECT * FROM restoration_history ORDER BY id DESC LIMIT ?", (limit,)
        ).fetchall()

    return [_row_to_restoration_dict(row) for row in rows]


def get_restoration_by_id(record_id: int) -> Optional[Dict[str, Any]]:
    """Retrieves a single restoration record by ID or None."""
    init_db()
    with _get_connection() as conn:
        row = conn.execute(
            "SELECT * FROM restoration_history WHERE id = ?", (record_id,)
        ).fetchone()

    if not row:
        return None
    return _row_to_restoration_dict(row)


def _row_to_restoration_dict(row: sqlite3.Row) -> Dict[str, Any]:
    return {
        "id": row["id"],
        "timestamp": row["timestamp"],
        "original_filename": row["original_filename"],
        "original_image_path": row["original_image_path"],
        "mask_image_path": row["mask_image_path"],
        "restored_image_path": row["restored_image_path"],
        "original_image_url": row["original_image_url"],
        "mask_image_url": row["mask_image_url"],
        "restored_image_url": row["restored_image_url"],
        "restoration_method": row["restoration_method"],
        "processing_time_seconds": round(row["processing_time_seconds"], 3),
        "description": row["description"],
    }
