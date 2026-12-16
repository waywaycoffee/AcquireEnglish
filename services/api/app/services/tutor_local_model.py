"""Local tutor inference serialized across API and worker processes."""

import asyncio
import logging
from contextlib import asynccontextmanager

import httpx
from filelock import FileLock
from redis.asyncio import Redis
from redis.exceptions import RedisError

from app.config import settings
from app.services import reading_usage

log = logging.getLogger(__name__)

GPU_LOCK_KEY = "gpu:llm:lock"


@asynccontextmanager
async def _inference_lock(timeout: int):
    if settings.tutor_gpu_redis_url:
        async with Redis.from_url(
            settings.tutor_gpu_redis_url,
            socket_connect_timeout=2,
            socket_timeout=2,
        ) as redis:
            lock = redis.lock(GPU_LOCK_KEY, timeout=max(120, timeout + 30), blocking_timeout=2)
            async with lock:
                yield
    elif settings.tutor_gpu_lock_file:
        # The lock file must be shared by callers on this same workstation.
        with FileLock(settings.tutor_gpu_lock_file, timeout=0):
            yield
    else:
        raise RuntimeError("No local tutor inference lock configured")


async def generate_json(system: str, user: str, *, schema: dict) -> str | None:
    """Run one structured Ollama turn with an explicit inference lock."""
    timeout = max(1, settings.tutor_ollama_timeout_seconds)
    options = {"num_ctx": 4096, "num_predict": 1600}
    if settings.tutor_ollama_num_gpu is not None:
        options["num_gpu"] = settings.tutor_ollama_num_gpu
    try:
        async with _inference_lock(timeout):
            async with httpx.AsyncClient(timeout=timeout, trust_env=False) as client:
                async with asyncio.timeout(timeout):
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
                            "options": options,
                        },
                    )
                    response.raise_for_status()
                    payload = response.json()
                    if isinstance(payload, dict):
                        reading_usage.observe(
                            "ollama", payload.get("model") or settings.tutor_ollama_model,
                            {"prompt_tokens": payload.get("prompt_eval_count"),
                             "completion_tokens": payload.get("eval_count")},
                        )
                    return payload["message"]["content"]
    except (RedisError, httpx.HTTPError, OSError, KeyError, TypeError, ValueError, RuntimeError) as exc:
        log.warning("Local tutor turn unavailable (%s)", type(exc).__name__)
        return None
