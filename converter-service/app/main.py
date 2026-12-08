"""FastAPI wrapper around the LibreOffice PPTX -> PDF converter."""

from __future__ import annotations

import asyncio
import os

from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.responses import Response

from .converter import (
    DEFAULT_MAX_BYTES,
    DEFAULT_TIMEOUT_SECONDS,
    ConverterError,
    convert_pptx_bytes,
    find_soffice,
)

app = FastAPI(title="Highlight PPTX Converter", version="0.1.0")


def _pdf_filename(original: str | None) -> str:
    """Derive a safe PDF download name from the uploaded filename."""

    stem = os.path.splitext(os.path.basename(original or ""))[0] or "presentation"
    stem = stem.replace('"', "").replace("\r", "").replace("\n", "")
    return f"{stem}.pdf"


@app.get("/health")
async def health() -> dict[str, object]:
    """Report service health and LibreOffice availability."""

    soffice = find_soffice()
    return {
        "status": "ok",
        "libreoffice_available": soffice is not None,
        "soffice_path": soffice,
    }


@app.post("/convert")
async def convert(file: UploadFile = File(...)) -> Response:
    """Convert a multipart ``file`` upload (.pptx) to PDF bytes."""

    # Read at most one byte past the limit so huge uploads are rejected
    # without buffering the whole request body.
    data = await file.read(DEFAULT_MAX_BYTES + 1)
    try:
        pdf_bytes = await asyncio.to_thread(
            convert_pptx_bytes,
            data,
            file.filename or "",
            DEFAULT_MAX_BYTES,
            DEFAULT_TIMEOUT_SECONDS,
        )
    except ConverterError as exc:
        raise HTTPException(status_code=exc.status_code, detail=str(exc)) from exc

    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={
            "Content-Disposition": (
                f'attachment; filename="{_pdf_filename(file.filename)}"'
            )
        },
    )
