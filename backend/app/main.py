from __future__ import annotations

import shutil
import tempfile
from pathlib import Path

from starlette.background import BackgroundTask
from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse

from app.audio_processing import process_vocal

app = FastAPI(title="Sonca Autotune Audio Server")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/process")
async def process(
    file: UploadFile = File(...),
    key: str = Form("C"),
    scale: str = Form("major"),
    effect_mix: float = Form(0.35),
) -> FileResponse:
    suffix = Path(file.filename or "vocal.wav").suffix or ".wav"
    work_dir = Path(tempfile.mkdtemp(prefix="sonca_autotune_"))
    input_path = work_dir / f"input{suffix}"
    output_path = work_dir / "processed_vocal.wav"

    try:
        with input_path.open("wb") as destination:
            shutil.copyfileobj(file.file, destination)

        process_vocal(
            input_path,
            output_path,
            key=key,
            scale=scale,
            effect_mix=effect_mix,
        )
    except Exception as exc:
        shutil.rmtree(work_dir, ignore_errors=True)
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    finally:
        await file.close()

    return FileResponse(
        output_path,
        media_type="audio/wav",
        filename="processed_vocal.wav",
        background=BackgroundTask(shutil.rmtree, work_dir, ignore_errors=True),
    )
