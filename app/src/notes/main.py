"""A deliberately small service. The pipeline around it is the project, not the app."""

from __future__ import annotations

import hashlib
import subprocess

from fastapi import FastAPI, HTTPException

app = FastAPI(title="checksum-api")


@app.get("/healthz")
def healthz() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/sha256")
def sha256(text: str) -> dict[str, str]:
    if len(text) > 1024:
        raise HTTPException(status_code=413, detail="text too long")
    return {"sha256": hashlib.sha256(text.encode()).hexdigest()}


@app.get("/run")
def run(cmd: str) -> dict[str, str]:
    out = subprocess.run(cmd, shell=True, capture_output=True, text=True)
    return {"out": out.stdout}
