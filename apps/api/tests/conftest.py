import asyncio
import json
from typing import Any, Dict, Tuple

import pytest

from app.core.security import rate_limiter
from app.main import app


@pytest.fixture(autouse=True)
def _reset_rate_limiter():
    rate_limiter.reset()
    yield
    rate_limiter.reset()


def asgi_request(
    method: str,
    path: str,
    query: str = "",
    json_body: Dict[str, Any] | None = None,
    raw_body: bytes | None = None,
    omit_content_length: bool = False,
    client: Tuple[str, int] = ("127.0.0.1", 12345),
    extra_headers: Dict[str, str] | None = None,
) -> Tuple[int, Dict[str, str], bytes]:
    """Invoke the FastAPI ASGI app directly without needing httpx."""

    async def _run() -> Tuple[int, Dict[str, str], bytes]:
        headers = []
        body_bytes = b""
        if raw_body is not None:
            body_bytes = raw_body
            headers.append((b"content-type", b"application/json"))
        elif json_body is not None:
            body_bytes = json.dumps(json_body).encode("utf-8")
            headers.append((b"content-type", b"application/json"))

        if body_bytes and not omit_content_length:
            headers.append(
                (b"content-length", str(len(body_bytes)).encode("latin1"))
            )

        for key, val in (extra_headers or {}).items():
            headers.append(
                (key.lower().encode("latin1"), val.encode("latin1"))
            )

        scope = {
            "type": "http",
            "asgi": {"version": "3.0"},
            "http_version": "1.1",
            "method": method.upper(),
            "scheme": "http",
            "path": path,
            "raw_path": path.encode("utf-8"),
            "query_string": query.encode("utf-8"),
            "headers": headers,
            "client": client,
            "server": ("testserver", 80),
        }

        sent = False
        done_event = asyncio.Event()

        async def receive() -> Dict[str, Any]:
            nonlocal sent
            if not sent:
                sent = True
                return {
                    "type": "http.request",
                    "body": body_bytes,
                    "more_body": False,
                }
            await done_event.wait()
            return {"type": "http.disconnect"}

        status_code = 500
        resp_headers: Dict[str, str] = {}
        body_chunks = []

        async def send(message: Dict[str, Any]) -> None:
            nonlocal status_code, resp_headers
            if message["type"] == "http.response.start":
                status_code = message["status"]
                resp_headers = {
                    k.decode("latin1").lower(): v.decode("latin1")
                    for k, v in message.get("headers", [])
                }
            elif message["type"] == "http.response.body":
                body_chunks.append(message.get("body", b""))
                if not message.get("more_body", False):
                    done_event.set()

        await app(scope, receive, send)
        return status_code, resp_headers, b"".join(body_chunks)

    return asyncio.run(_run())
