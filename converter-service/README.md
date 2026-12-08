# PPTX → PDF Converter Service

A small stateless FastAPI service that turns `.pptx` uploads into PDFs with
headless LibreOffice. The iPad app (`PPTXConverterClient`) posts a multipart
field named `file` to `POST /convert` and caches the PDF it gets back, so the
service never stores uploads.

## API

| Method | Path | Description |
| --- | --- | --- |
| `GET` | `/health` | Returns `{"status": "ok", "libreoffice_available": bool, "soffice_path": str \| null}`. |
| `POST` | `/convert` | Accepts `multipart/form-data` with a `.pptx` in the `file` field. Returns `application/pdf` with a `Content-Disposition` attachment header. |

Limits: 50 MiB per upload (read at most one byte past the limit), 90 second
conversion timeout.

## Errors

| Exception | HTTP | Meaning |
| --- | --- | --- |
| `InvalidFileError` | 400 | Missing filename, non-`.pptx` extension, or empty payload. |
| `FileTooLargeError` | 413 | Upload exceeds the size limit. |
| `ConversionFailedError` | 500 | LibreOffice failed or produced something that is not a PDF. |
| `ConverterUnavailableError` | 503 | LibreOffice is not installed or could not be started. |
| `ConversionTimeoutError` | 504 | LibreOffice did not finish in time. |

Errors are returned as JSON `{"detail": "..."}`.

## Requirements

- Python 3.11+
- LibreOffice (`soffice`) installed, or `SOFFICE_BIN` pointing at it.

`find_soffice()` checks `SOFFICE_BIN`, then `soffice`/`libreoffice` on `PATH`,
then the standard macOS (`/Applications/LibreOffice.app/Contents/MacOS/soffice`)
and Linux install locations.

## Run locally

```sh
cd converter-service
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8080
```

## Docker

```sh
docker build -t highlight-converter converter-service
docker run --rm -p 8080:8080 highlight-converter
```

The image is based on `python:3.12-slim`, installs `libreoffice-impress` plus
the DejaVu/Liberation fonts, runs as a non-root user and listens on port 8080.

## Tests

```sh
python3 -m unittest discover -s converter-service/tests -p 'test_*.py' -v
```

The converter tests use only the standard library. The FastAPI endpoint tests
are skipped automatically unless `fastapi`, `httpx` and `python-multipart` are
installed.
