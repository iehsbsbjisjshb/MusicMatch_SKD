"""Алгоритм матчинга по музыкальному вкусу."""

from fastapi import APIRouter, Query
from pydantic import BaseModel

router = APIRouter()


class UserMusicProfile(BaseModel):
    user_id: str
    genres: list[str]
    artists: list[str]
    tracks: list[str] = []


def jaccard_similarity(set_a: set, set_b: set) -> float:
    """Коэффициент Жаккара — мера похожести двух множеств (0.0 - 1.0)."""
    if not set_a and not set_b:
        return 0.0
    intersection = len(set_a & set_b)
    union = len(set_a | set_b)
    return intersection / union if union > 0 else 0.0


def calculate_match_score(profile_a: dict, profile_b: dict) -> dict:
    """
    Вычисляет совпадение музыкального вкуса.
    
    Вес:
    - Жанры: 40%
    - Исполнители: 60%
    """
    genres_a = set(g.lower() for g in profile_a.get("genres", []))
    genres_b = set(g.lower() for g in profile_b.get("genres", []))

    artists_a = set(a.lower() for a in profile_a.get("artists", []))
    artists_b = set(a.lower() for a in profile_b.get("artists", []))

    genre_score = jaccard_similarity(genres_a, genres_b)
    artist_score = jaccard_similarity(artists_a, artists_b)

    # Взвешенный итоговый балл
    total_score = genre_score * 0.4 + artist_score * 0.6

    return {
        "score": round(total_score, 3),
        "common_genres": list(genres_a & genres_b),
        "common_artists": list(artists_a & artists_b),
        "genre_score": round(genre_score, 3),
        "artist_score": round(artist_score, 3),
    }


@router.post("/score")
async def get_match_score(profile_a: UserMusicProfile, profile_b: UserMusicProfile):
    """Вычислить совпадение между двумя профилями."""
    result = calculate_match_score(profile_a.dict(), profile_b.dict())
    return result


@router.get("/candidates/{user_id}")
async def get_match_candidates(
    user_id: str,
    min_score: float = Query(0.3, ge=0.0, le=1.0),
    limit: int = Query(10, ge=1, le=50),
):
    """
    Получить список кандидатов для свайпа.
    В реальном приложении — запрос к БД с фильтрацией по score.
    """
    # Мок-ответ для демонстрации
    return {
        "user_id": user_id,
        "candidates": [
            {
                "user": {
                    "id": "mock_user_1",
                    "username": "Алёна К.",
                    "age": 23,
                    "city": "Москва",
                    "favorite_genres": ["Инди-рок", "Джаз"],
                    "public_key": "mock_public_key_base64",
                },
                "common_genres": ["Инди-рок"],
                "common_artists": ["Arctic Monkeys"],
                "score": 0.84,
            }
        ],
    }
