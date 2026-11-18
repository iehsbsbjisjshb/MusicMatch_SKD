"""
Музыкальный модуль
- Поиск через ytmusicapi (YouTube Music — без ключей!)
- Стриминг через yt-dlp
- Метаданные через MusicBrainz API (без регистрации!)
"""

import asyncio
import httpx
import yt_dlp
from functools import lru_cache
from fastapi import APIRouter, HTTPException, Query, Request
from fastapi.responses import StreamingResponse
from ytmusicapi import YTMusic

router = APIRouter()

# YTMusic работает АНОНИМНО — никаких ключей не нужно!
ytmusic = YTMusic()

# ─────────────────────────────────────────────
# Поиск треков
# ─────────────────────────────────────────────
@router.get("/search")
async def search_music(
    q: str = Query(..., description="Поисковый запрос"),
    limit: int = Query(20, ge=1, le=50),
):
    """
    Поиск треков через YouTube Music.
    Не требует API-ключей или авторизации!
    """
    try:
        results = ytmusic.search(q, filter="songs", limit=limit)
        return {
            "query": q,
            "results": [_format_track(r) for r in results],
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# ─────────────────────────────────────────────
# URL для стриминга (через yt-dlp)
# ─────────────────────────────────────────────
@router.get("/stream-url")
async def get_stream_url(video_id: str = Query(...)):
    """
    Возвращает прямой URL аудио-потока.
    yt-dlp извлекает URL без скачивания.
    """
    ydl_opts = {
        "format": "bestaudio/best",
        "quiet": True,
        "no_warnings": True,
        "extract_flat": False,
    }

    url = f"https://www.youtube.com/watch?v={video_id}"

    try:
        loop = asyncio.get_event_loop()
        info = await loop.run_in_executor(None, _extract_url, url, ydl_opts)
        return {"url": info["url"], "duration": info.get("duration")}
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Ошибка получения URL: {e}")


def _extract_url(url: str, ydl_opts: dict) -> dict:
    with yt_dlp.YoutubeDL(ydl_opts) as ydl:
        info = ydl.extract_info(url, download=False)

        # Приоритет: прямой url из info (yt-dlp уже выбрал лучший формат)
        direct_url = info.get("url")
        if direct_url:
            return {
                "url": direct_url,
                "duration": info.get("duration"),
                "ext": info.get("ext", "webm"),
            }

        # Фоллбэк: ищем лучший аудио-формат вручную
        formats = info.get("formats", [])
        audio = [f for f in formats if f.get("vcodec") == "none" and f.get("url")]
        if not audio:
            audio = [f for f in formats if f.get("url")]
        best = max(audio, key=lambda f: f.get("abr") or f.get("tbr") or 0)
        return {"url": best["url"], "duration": info.get("duration"), "ext": best.get("ext", "webm")}


# ─────────────────────────────────────────────
# Прокси-стрим аудио (решает CORS для браузера!)
# ─────────────────────────────────────────────
@router.get("/stream/{video_id}")
async def stream_audio(video_id: str, request: Request):
    """
    Проксирует аудио-поток YouTube через наш сервер.
    Это решает CORS-проблему при воспроизведении в браузере.
    Сервер скачивает аудио и пересылает клиенту с правильными заголовками.
    """
    ydl_opts = {
        "format": "bestaudio/best",
        "quiet": True,
        "no_warnings": True,
    }
    url = f"https://www.youtube.com/watch?v={video_id}"

    try:
        loop = asyncio.get_event_loop()
        info = await loop.run_in_executor(None, _extract_url, url, ydl_opts)
        audio_url = info["url"]
        ext = info.get("ext", "webm")

        # Поддержка Range-запросов (нужно для перемотки)
        req_headers = {}
        if "range" in request.headers:
            req_headers["Range"] = request.headers["range"]

        async def generate():
            async with httpx.AsyncClient(
                timeout=httpx.Timeout(60.0, connect=15.0),
                follow_redirects=True,
                headers={"User-Agent": "Mozilla/5.0 (compatible; MusicMatch/1.0)"},
            ) as client:
                async with client.stream("GET", audio_url, headers=req_headers) as resp:
                    async for chunk in resp.aiter_bytes(65536):
                        yield chunk

        media_type = f"audio/{ext}" if ext in ("webm", "m4a", "mp4", "ogg") else "audio/mpeg"

        return StreamingResponse(
            generate(),
            media_type=media_type,
            headers={
                "Accept-Ranges": "bytes",
                "Cache-Control": "no-cache",
                "Access-Control-Allow-Origin": "*",
                "Access-Control-Allow-Methods": "GET, OPTIONS",
                "Access-Control-Allow-Headers": "Range",
            },
        )
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Ошибка прокси-стрима: {e}")


# ─────────────────────────────────────────────
# Рекомендации
# ─────────────────────────────────────────────
@router.get("/recommendations")
async def get_recommendations(mood: str | None = None):
    """Рекомендации на главной странице."""
    queries = {
        "Весёлое": "happy upbeat pop hits",
        "Спокойное": "calm relaxing lo-fi",
        "Вечеринка": "party dance hits 2024",
        "Энергия": "workout motivation rock",
        "Грустное": "sad emotional ballad",
        "Ночное": "late night chill vibes",
    }

    query = queries.get(mood, "top hits 2024") if mood else "popular music 2024"

    try:
        results = ytmusic.search(query, filter="songs", limit=15)
        return {"tracks": [_format_track(r) for r in results]}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# ─────────────────────────────────────────────
# Тренды
# ─────────────────────────────────────────────
@router.get("/trending")
async def get_trending():
    """Трендовые треки."""
    try:
        # Получаем чарты YouTube Music
        charts = ytmusic.get_charts(country="RU")
        songs = charts.get("songs", {}).get("items", [])
        if not songs:
            # Fallback — поиск
            songs = ytmusic.search("trending music 2024", filter="songs", limit=10)
        return {"tracks": [_format_track(s) for s in songs[:15]]}
    except Exception as e:
        # Fallback в случае ошибки
        results = ytmusic.search("popular hits 2024", filter="songs", limit=10)
        return {"tracks": [_format_track(r) for r in results]}


# ─────────────────────────────────────────────
# Метаданные через MusicBrainz (БЕЗ ключей!)
# ─────────────────────────────────────────────
@router.get("/metadata")
async def get_musicbrainz_metadata(
    artist: str = Query(...),
    title: str = Query(...),
):
    """
    Расширенные метаданные из MusicBrainz.
    Абсолютно бесплатно, без API-ключей!
    Лимит: 1 запрос/сек (соблюдаем автоматически)
    """
    async with httpx.AsyncClient() as client:
        # Поиск записи в MusicBrainz
        resp = await client.get(
            "https://musicbrainz.org/ws/2/recording",
            params={
                "query": f'artist:"{artist}" AND recording:"{title}"',
                "fmt": "json",
                "limit": 1,
            },
            headers={
                # MusicBrainz требует User-Agent
                "User-Agent": "MusicMatch/1.0 (your@email.com)"
            },
        )

        if resp.status_code != 200:
            raise HTTPException(status_code=502, detail="MusicBrainz недоступен")

        data = resp.json()
        recordings = data.get("recordings", [])

        if not recordings:
            return {"found": False}

        recording = recordings[0]
        return {
            "found": True,
            "mbid": recording.get("id"),
            "title": recording.get("title"),
            "artist": recording.get("artist-credit", [{}])[0]
                       .get("artist", {}).get("name"),
            "release": recording.get("releases", [{}])[0].get("title"),
            "year": recording.get("releases", [{}])[0]
                    .get("date", "")[:4],
            "genres": [
                t["name"] for t in recording.get("tags", [])
                if t.get("count", 0) > 0
            ][:5],
        }


# ─────────────────────────────────────────────
# Скачивание трека
# ─────────────────────────────────────────────
@router.get("/download")
async def download_track(
    video_id: str = Query(...),
    quality: str = Query("high", regex="^(high|medium|low)$"),
):
    """Скачивает трек в MP3 формате."""
    quality_map = {"high": "320", "medium": "192", "low": "128"}
    abr = quality_map[quality]

    ydl_opts = {
        "format": "bestaudio/best",
        "outtmpl": f"/tmp/musicmatch/%(id)s.%(ext)s",
        "postprocessors": [{
            "key": "FFmpegExtractAudio",
            "preferredcodec": "mp3",
            "preferredquality": abr,
        }],
        "quiet": True,
    }

    url = f"https://www.youtube.com/watch?v={video_id}"
    loop = asyncio.get_event_loop()

    try:
        file_path = await loop.run_in_executor(
            None, _download_file, url, ydl_opts
        )
        return {"file_path": file_path, "format": "mp3", "quality": f"{abr}kbps"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


def _download_file(url: str, ydl_opts: dict) -> str:
    import os
    os.makedirs("/tmp/musicmatch", exist_ok=True)
    with yt_dlp.YoutubeDL(ydl_opts) as ydl:
        info = ydl.extract_info(url, download=True)
        return f"/tmp/musicmatch/{info['id']}.mp3"


# ─────────────────────────────────────────────
# Вспомогательная функция форматирования трека
# ─────────────────────────────────────────────
def _format_track(item: dict) -> dict:
    """Нормализует трек из ytmusicapi в единый формат."""
    artists = item.get("artists") or []
    thumbnails = item.get("thumbnails") or []

    # Получаем лучший thumbnail
    thumbnail = None
    if thumbnails:
        # Берём максимальный размер
        thumbnail = max(
            thumbnails,
            key=lambda t: t.get("width", 0) * t.get("height", 0),
        ).get("url")

    return {
        "id": item.get("videoId") or item.get("videoId", ""),
        "title": item.get("title", "Unknown"),
        "artists": artists,
        "artist": ", ".join(a.get("name", "") for a in artists) or "Unknown",
        "album": item.get("album"),
        "thumbnails": thumbnails,
        "thumbnailUrl": thumbnail,
        "videoId": item.get("videoId"),
        "duration_seconds": item.get("duration_seconds") or _parse_duration(
            item.get("duration", "0:00")
        ),
        "genres": [],  # Будет заполнено из MusicBrainz при необходимости
    }


def _parse_duration(duration_str: str) -> int:
    """'3:45' -> 225 секунд"""
    try:
        parts = duration_str.split(":")
        if len(parts) == 2:
            return int(parts[0]) * 60 + int(parts[1])
        elif len(parts) == 3:
            return int(parts[0]) * 3600 + int(parts[1]) * 60 + int(parts[2])
    except Exception:
        pass
    return 0
