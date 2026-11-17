"""
MusicMatch Backend — FastAPI
Музыкальный модуль: YouTube Music + MusicBrainz (без регистрации!)
"""

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from contextlib import asynccontextmanager
import uvicorn

from music.router import router as music_router
from messaging.router import router as messaging_router
from matching.router import router as matching_router
from auth.router import router as auth_router
from auth.database import init_db


@asynccontextmanager
async def lifespan(app: FastAPI):
    await init_db()  # Создаём таблицы при старте
    yield


app = FastAPI(lifespan=lifespan,
    title="MusicMatch API",
    description="Backend for MusicMatch — streaming + social + E2E chat",
    version="1.0.0",
)

# CORS для Flutter приложения
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # В продакшне — конкретный домен
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(music_router, prefix="/music", tags=["music"])
app.include_router(messaging_router, prefix="/messaging", tags=["messaging"])
app.include_router(matching_router, prefix="/matching", tags=["matching"])
app.include_router(auth_router, prefix="/auth", tags=["auth"])


@app.get("/health")
async def health_check():
    return {"status": "ok", "version": "1.0.0"}


if __name__ == "__main__":
    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)
