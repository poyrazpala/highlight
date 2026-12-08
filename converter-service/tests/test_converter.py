"""Unit tests for the PPTX -> PDF converter service."""

from __future__ import annotations

import os
import subprocess
import sys
import unittest
from unittest import mock

SERVICE_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if SERVICE_ROOT not in sys.path:
    sys.path.insert(0, SERVICE_ROOT)

from app import converter
from app.converter import (
    ConversionFailedError,
    ConversionTimeoutError,
    ConverterUnavailableError,
    FileTooLargeError,
    InvalidFileError,
    convert_pptx_bytes,
    find_soffice,
)

try:
    import fastapi  # noqa: F401
    import httpx  # noqa: F401
except ImportError:
    FASTAPI_AVAILABLE = False
else:
    FASTAPI_AVAILABLE = True

FAKE_PDF = b"%PDF-1.7\n% fake pdf\n"
PPTX_MIME = (
    "application/vnd.openxmlformats-officedocument.presentationml.presentation"
)


def _run_soffice_success(command, **kwargs):
    """Fake subprocess.run that writes a PDF where soffice would."""

    outdir = command[command.index("--outdir") + 1]
    input_path = command[-1]
    stem = os.path.splitext(os.path.basename(input_path))[0]
    with open(os.path.join(outdir, stem + ".pdf"), "wb") as handle:
        handle.write(FAKE_PDF)
    return subprocess.CompletedProcess(command, 0, stdout=b"converted", stderr=b"")


class FindSofficeTests(unittest.TestCase):
    def test_env_var_takes_priority(self):
        with mock.patch.dict(os.environ, {"SOFFICE_BIN": "/custom/soffice"}), \
                mock.patch.object(converter.shutil, "which", return_value=None), \
                mock.patch.object(
                    converter.os.path,
                    "isfile",
                    side_effect=lambda path: path == "/custom/soffice",
                ), \
                mock.patch.object(converter.os, "access", return_value=True), \
                mock.patch.object(converter.glob, "glob", return_value=[]):
            self.assertEqual(find_soffice(), "/custom/soffice")

    def test_falls_back_to_path_lookup(self):
        with mock.patch.dict(os.environ, {"SOFFICE_BIN": ""}), \
                mock.patch.object(
                    converter.shutil,
                    "which",
                    side_effect=lambda name: (
                        "/usr/local/bin/soffice" if name == "soffice" else None
                    ),
                ), \
                mock.patch.object(converter.os.path, "isfile", return_value=True), \
                mock.patch.object(converter.os, "access", return_value=True), \
                mock.patch.object(converter.glob, "glob", return_value=[]):
            self.assertEqual(find_soffice(), "/usr/local/bin/soffice")

    def test_returns_none_when_nothing_is_found(self):
        with mock.patch.dict(os.environ, {"SOFFICE_BIN": ""}), \
                mock.patch.object(converter.shutil, "which", return_value=None), \
                mock.patch.object(converter.os.path, "isfile", return_value=False), \
                mock.patch.object(converter.glob, "glob", return_value=[]):
            self.assertIsNone(find_soffice())


class ConvertPptxBytesTests(unittest.TestCase):
    def test_rejects_missing_filename(self):
        with self.assertRaises(InvalidFileError):
            convert_pptx_bytes(b"data", "", soffice_bin="/usr/bin/soffice")

    def test_rejects_non_pptx_extension(self):
        with self.assertRaises(InvalidFileError):
            convert_pptx_bytes(b"data", "deck.pdf", soffice_bin="/usr/bin/soffice")

    def test_rejects_empty_payload(self):
        with self.assertRaises(InvalidFileError):
            convert_pptx_bytes(b"", "deck.pptx", soffice_bin="/usr/bin/soffice")

    def test_rejects_oversized_payload(self):
        with self.assertRaises(FileTooLargeError):
            convert_pptx_bytes(
                b"x" * 11, "deck.pptx", max_bytes=10, soffice_bin="/usr/bin/soffice"
            )

    def test_rejects_when_soffice_is_missing(self):
        with mock.patch.object(converter, "find_soffice", return_value=None):
            with self.assertRaises(ConverterUnavailableError):
                convert_pptx_bytes(b"data", "deck.pptx")

    def test_maps_timeout(self):
        with mock.patch.object(
            converter, "find_soffice", return_value="/usr/bin/soffice"
        ), mock.patch.object(
            converter.subprocess,
            "run",
            side_effect=subprocess.TimeoutExpired(cmd="soffice", timeout=5),
        ):
            with self.assertRaises(ConversionTimeoutError):
                convert_pptx_bytes(b"data", "deck.pptx", timeout_seconds=5)

    def test_maps_os_error_to_unavailable(self):
        with mock.patch.object(
            converter, "find_soffice", return_value="/usr/bin/soffice"
        ), mock.patch.object(
            converter.subprocess, "run", side_effect=OSError("not executable")
        ):
            with self.assertRaises(ConverterUnavailableError):
                convert_pptx_bytes(b"data", "deck.pptx")

    def test_maps_nonzero_exit_to_failure(self):
        completed = subprocess.CompletedProcess(
            ["soffice"], 1, stdout=b"", stderr=b"boom"
        )
        with mock.patch.object(
            converter, "find_soffice", return_value="/usr/bin/soffice"
        ), mock.patch.object(converter.subprocess, "run", return_value=completed):
            with self.assertRaises(ConversionFailedError) as raised:
                convert_pptx_bytes(b"data", "deck.pptx")
        self.assertIn("boom", str(raised.exception))

    def test_maps_missing_output_to_failure(self):
        completed = subprocess.CompletedProcess(["soffice"], 0, stdout=b"", stderr=b"")
        with mock.patch.object(
            converter, "find_soffice", return_value="/usr/bin/soffice"
        ), mock.patch.object(converter.subprocess, "run", return_value=completed):
            with self.assertRaises(ConversionFailedError):
                convert_pptx_bytes(b"data", "deck.pptx")

    def test_rejects_non_pdf_output(self):
        def run_writes_garbage(command, **kwargs):
            outdir = command[command.index("--outdir") + 1]
            with open(os.path.join(outdir, "deck.pdf"), "wb") as handle:
                handle.write(b"not a pdf")
            return subprocess.CompletedProcess(command, 0, stdout=b"", stderr=b"")

        with mock.patch.object(
            converter, "find_soffice", return_value="/usr/bin/soffice"
        ), mock.patch.object(converter.subprocess, "run", side_effect=run_writes_garbage):
            with self.assertRaises(ConversionFailedError):
                convert_pptx_bytes(b"data", "deck.pptx")

    def test_successful_conversion_returns_pdf_and_cleans_up(self):
        with mock.patch.object(
            converter, "find_soffice", return_value="/usr/bin/soffice"
        ), mock.patch.object(
            converter.subprocess, "run", side_effect=_run_soffice_success
        ) as run_mock:
            result = convert_pptx_bytes(
                b"pptx-bytes", "deck.pptx", timeout_seconds=30
            )

        self.assertTrue(result.startswith(b"%PDF"))
        self.assertEqual(result, FAKE_PDF)

        command = run_mock.call_args.args[0]
        self.assertEqual(run_mock.call_args.kwargs["timeout"], 30)
        self.assertIn("--headless", command)
        self.assertIn("--nologo", command)
        self.assertIn("--nofirststartwizard", command)
        self.assertEqual(command[command.index("--convert-to") + 1], "pdf")
        profile_arg = next(
            part for part in command if part.startswith("-env:UserInstallation=")
        )
        self.assertTrue(profile_arg.startswith("-env:UserInstallation=file://"))
        self.assertTrue(profile_arg.endswith("/profile"))
        outdir = command[command.index("--outdir") + 1]
        self.assertFalse(os.path.exists(outdir))


@unittest.skipUnless(
    FASTAPI_AVAILABLE, "fastapi and httpx are not installed"
)
class FastAPIEndpointTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from fastapi.testclient import TestClient

        try:
            from app.main import app
        except RuntimeError as exc:  # python-multipart missing
            raise unittest.SkipTest(f"FastAPI app unavailable: {exc}") from exc
        cls.client = TestClient(app)

    def test_health_reports_libreoffice(self):
        with mock.patch(
            "app.main.find_soffice", return_value="/usr/bin/soffice"
        ):
            response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {
                "status": "ok",
                "libreoffice_available": True,
                "soffice_path": "/usr/bin/soffice",
            },
        )

    def test_health_without_libreoffice(self):
        with mock.patch("app.main.find_soffice", return_value=None):
            response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {
                "status": "ok",
                "libreoffice_available": False,
                "soffice_path": None,
            },
        )

    def test_convert_returns_pdf(self):
        with mock.patch(
            "app.main.convert_pptx_bytes", return_value=FAKE_PDF
        ) as convert_mock:
            response = self.client.post(
                "/convert", files={"file": ("deck.pptx", b"pptx-bytes", PPTX_MIME)}
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.headers["content-type"], "application/pdf")
        self.assertEqual(response.content, FAKE_PDF)
        self.assertIn('filename="deck.pdf"', response.headers["content-disposition"])
        args = convert_mock.call_args.args
        self.assertEqual(args[1], "deck.pptx")

    def test_convert_maps_converter_errors(self):
        cases = [
            (InvalidFileError("bad file"), 400),
            (FileTooLargeError("too big"), 413),
            (ConverterUnavailableError("no soffice"), 503),
            (ConversionTimeoutError("too slow"), 504),
            (ConversionFailedError("failed"), 500),
        ]
        for error, expected_status in cases:
            with self.subTest(status=expected_status), mock.patch(
                "app.main.convert_pptx_bytes", side_effect=error
            ):
                response = self.client.post(
                    "/convert",
                    files={"file": ("deck.pptx", b"pptx-bytes", PPTX_MIME)},
                )
                self.assertEqual(response.status_code, expected_status)
                self.assertEqual(response.json()["detail"], str(error))


if __name__ == "__main__":
    unittest.main()
