"""PPTX -> PDF conversion using a headless LibreOffice process.

The module is framework-free on purpose: it can be unit tested without
FastAPI or a LibreOffice installation.
"""

from __future__ import annotations

import glob
import os
import pathlib
import shutil
import subprocess
import tempfile
from typing import Final

DEFAULT_MAX_BYTES: Final = 50 * 1024 * 1024
DEFAULT_TIMEOUT_SECONDS: Final = 90

_PPTX_SUFFIX: Final = ".pptx"
_PDF_MAGIC: Final = b"%PDF"

_MACOS_SOFFICE_PATHS: Final = (
    "/Applications/LibreOffice.app/Contents/MacOS/soffice",
)
_LINUX_SOFFICE_PATHS: Final = (
    "/usr/bin/soffice",
    "/usr/bin/libreoffice",
    "/usr/local/bin/soffice",
    "/usr/local/bin/libreoffice",
    "/opt/libreoffice/program/soffice",
    "/snap/bin/libreoffice",
)
_LINUX_SOFFICE_GLOBS: Final = (
    "/opt/libreoffice*/program/soffice",
)


class ConverterError(Exception):
    """Base class for converter failures mapped to HTTP responses."""

    status_code = 500

    def __init__(self, message: str) -> None:
        super().__init__(message)
        self.message = message


class InvalidFileError(ConverterError):
    """The upload is missing, empty, not a .pptx, or otherwise unusable."""

    status_code = 400


class FileTooLargeError(ConverterError):
    """The upload exceeds the configured size limit."""

    status_code = 413


class ConverterUnavailableError(ConverterError):
    """LibreOffice is not installed or could not be started."""

    status_code = 503


class ConversionTimeoutError(ConverterError):
    """LibreOffice did not finish within the timeout."""

    status_code = 504


class ConversionFailedError(ConverterError):
    """LibreOffice ran but did not produce a valid PDF."""

    status_code = 500


def find_soffice() -> str | None:
    """Locate the LibreOffice executable, or return None.

    ``SOFFICE_BIN`` wins when set, then anything on ``PATH``, then the
    standard macOS and Linux install locations.
    """

    candidates: list[str] = []

    env_bin = os.environ.get("SOFFICE_BIN", "").strip()
    if env_bin:
        candidates.append(env_bin)

    for name in ("soffice", "libreoffice"):
        found = shutil.which(name)
        if found:
            candidates.append(found)

    candidates.extend(_MACOS_SOFFICE_PATHS)
    candidates.extend(_LINUX_SOFFICE_PATHS)
    for pattern in _LINUX_SOFFICE_GLOBS:
        candidates.extend(sorted(glob.glob(pattern)))

    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def convert_pptx_bytes(
    data: bytes,
    filename: str,
    max_bytes: int = DEFAULT_MAX_BYTES,
    timeout_seconds: int = DEFAULT_TIMEOUT_SECONDS,
    soffice_bin: str | None = None,
) -> bytes:
    """Convert PPTX ``data`` to PDF bytes.

    The upload is written to an isolated temporary directory that also holds
    the LibreOffice profile, so concurrent conversions never share state.
    """

    if not filename or not filename.strip():
        raise InvalidFileError("A .pptx filename is required.")

    safe_name = os.path.basename(filename.strip())
    if not safe_name.lower().endswith(_PPTX_SUFFIX):
        raise InvalidFileError("Only .pptx files are supported.")
    if not data:
        raise InvalidFileError("The uploaded file is empty.")
    if len(data) > max_bytes:
        raise FileTooLargeError(f"The file exceeds the {max_bytes} byte limit.")

    executable = soffice_bin or find_soffice()
    if not executable:
        raise ConverterUnavailableError("LibreOffice (soffice) is not available.")

    with tempfile.TemporaryDirectory(prefix="highlight-pptx-") as tmpdir:
        input_path = os.path.join(tmpdir, safe_name)
        with open(input_path, "wb") as handle:
            handle.write(data)

        profile_dir = os.path.join(tmpdir, "profile")
        os.makedirs(profile_dir, exist_ok=True)

        command = [
            executable,
            f"-env:UserInstallation={pathlib.Path(profile_dir).as_uri()}",
            "--headless",
            "--nologo",
            "--nofirststartwizard",
            "--convert-to",
            "pdf",
            "--outdir",
            tmpdir,
            input_path,
        ]

        try:
            completed = subprocess.run(
                command,
                capture_output=True,
                timeout=timeout_seconds,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise ConversionTimeoutError(
                f"Conversion timed out after {timeout_seconds} seconds."
            ) from exc
        except OSError as exc:
            raise ConverterUnavailableError(
                f"Could not start LibreOffice: {exc}"
            ) from exc

        if completed.returncode != 0:
            stderr = (completed.stderr or b"").decode("utf-8", "replace").strip()
            detail = f": {stderr}" if stderr else ""
            raise ConversionFailedError(
                f"LibreOffice exited with status {completed.returncode}{detail}"
            )

        expected_pdf = os.path.join(
            tmpdir, os.path.splitext(safe_name)[0] + ".pdf"
        )
        if not os.path.isfile(expected_pdf):
            produced = sorted(glob.glob(os.path.join(tmpdir, "*.pdf")))
            if not produced:
                raise ConversionFailedError(
                    "LibreOffice did not produce a PDF output."
                )
            expected_pdf = produced[0]

        with open(expected_pdf, "rb") as handle:
            pdf_bytes = handle.read()

        if not pdf_bytes.startswith(_PDF_MAGIC):
            raise ConversionFailedError(
                "LibreOffice output is not a valid PDF."
            )
        return pdf_bytes
