import asyncio
import json
from typing import Any, Dict, Tuple

from app.main import app


def asgi_request(
    method: str,
    path: str,
    query: str = "",
    json_body: Dict[str, Any] | None = None,
) -> Tuple[int, Dict[str, str], bytes]:
    """Invoke the FastAPI ASGI app directly without needing httpx."""

    async def _run() -> Tuple[int, Dict[str, str], bytes]:
        headers = []
        raw_body = b""
        if json_body is not None:
            raw_body = json.dumps(json_body).encode("utf-8")
            headers.append((b"content-type", b"application/json"))
            headers.append((b"content-length", str(len(raw_body)).encode()))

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
                    "body": raw_body,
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
