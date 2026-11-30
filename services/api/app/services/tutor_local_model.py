"""Local tutor inference serialized across API and worker processes."""

import asyncio
import logging

import httpx

from app.config import settings

log = logging.getLogger(__name__)

GPU_LOCK_KEY = "gpu:llm:lock"


async def generate_json(system: str, user: str, *, schema: dict) -> str | None:
    """Run one structured Ollama turn. A missing lock service blocks GPU work."""
    if not settings.tutor_gpu_redis_url:
        log.warning("Local tutor configured without the GPU lock service")
        return None

    from redis.asyncio import Redis
    from redis.exceptions import RedisError

    try:
        async with Redis.from_url(
            settings.tutor_gpu_redis_url,
            socket_connect_timeout=2,
            socket_timeout=2,
        ) as redis:
            lock = redis.lock(GPU_LOCK_KEY, timeout=120, blocking_timeout=2)
            async with lock:
                async with httpx.AsyncClient(timeout=55, trust_env=False) as client:
                    async with asyncio.timeout(60):
                        response = await client.post(
                            f"{settings.tutor_ollama_base_url.rstrip('/')}/api/chat",
                            json={
                                "model": settings.tutor_ollama_model,
                                "messages": [
                                    {"role": "system", "content": system},
                                    {"role": "user", "content": user},
                                ],
                                "stream": False,
                                "think": False,
                                "format": schema,
                                "keep_alive": 0,
                                "options": {"num_ctx": 8192, "num_predict": 1800},
                            },
                        )
                        response.raise_for_status()
                        return response.json()["message"]["content"]
    except (RedisError, httpx.HTTPError, TimeoutError, KeyError, TypeError, ValueError) as exc:
        log.warning("Local tutor turn unavailable (%s)", type(exc).__name__)
        return None
