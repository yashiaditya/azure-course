import os
import socket

from fastapi import FastAPI

app = FastAPI(title="inventory-api")
VERSION = os.getenv("APP_VERSION", "dev")
STOCK = {"widget": 120, "gadget": 45}


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


@app.get("/")
def root():
    return {"service": "inventory-api", "version": VERSION, "pod": socket.gethostname()}


@app.get("/stock/{item}")
def stock(item: str):
    return {"item": item, "available": STOCK.get(item, 0)}
