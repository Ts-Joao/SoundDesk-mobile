import ipaddress
import json
import math
import threading
import time
from collections import deque
from typing import Callable, Deque, Dict, Iterable, Tuple
from urllib.parse import urlparse

from fastapi import Request
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.core.config import settings
from app.core.exceptions import RateLimitExceededException

_BLOCKED_HOSTNAMES = {"localhost", "localhost.localdomain"}
_BLOCKED_SUFFIXES = (".local", ".internal", ".localhost", ".arpa")


def host_matches_domain(hostname: str | None, domains: Iterable[str]) -> bool:
    """Return True if hostname equals or is a subdomain of any domain."""
    if not hostname:
        return False
    host = hostname.strip().lower().rstrip(".")
    for domain in domains:
        d = domain.strip().lower().rstrip(".")
        if host == d or host.endswith(f".{d}"):
            return True
    return False


def is_safe_public_hostname(hostname: str | None) -> bool:
    """Reject localhost, internal domains, and private/loopback IP literals."""
    if not hostname:
        return False
    host = hostname.strip().lower().rstrip(".")
    if host in _BLOCKED_HOSTNAMES or any(
        host.endswith(suffix) for suffix in _BLOCKED_SUFFIXES
    ):
        return False

    try:
        ip = ipaddress.ip_address(host.strip("[]"))
    except ValueError:
        return "." in host

    return not (
        ip.is_private
        or ip.is_loopback
        or ip.is_link_local
        or ip.is_multicast
        or ip.is_reserved
        or ip.is_unspecified
    )


def validate_external_url(
    url: str,
    allowed_domains: Iterable[str] | None = None,
) -> Tuple[bool, str]:
    """Validate URL format, scheme, SSRF safety, and optional domain allowlist."""
    cleaned = (url or "").strip()
    if not cleaned:
        return False, "URL não informada."
    if len(cleaned) > settings.MAX_URL_LENGTH:
        return (
            False,
            f"URL excede o limite de {settings.MAX_URL_LENGTH} caracteres.",
        )
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in cleaned):
        return False, "URL contém caracteres inválidos."

    parsed = urlparse(cleaned)
    scheme = parsed.scheme.lower()
    if scheme not in ("http", "https"):
        return False, "Esquema de URL não permitido."
    if parsed.username or parsed.password:
        return False, "Credenciais embutidas na URL não são permitidas."

    hostname = parsed.hostname
    if not is_safe_public_hostname(hostname):
        return False, "Host de destino não permitido."

    if allowed_domains is not None and not host_matches_domain(
        hostname, allowed_domains
    ):
        return False, "Domínio não suportado."

    return True, cleaned


def get_client_ip(request: Request) -> str:
    """Extract client IP, trusting X-Forwarded-For only when configured."""
    if settings.TRUST_PROXY_HEADERS:
        forwarded_for = request.headers.get("x-forwarded-for", "")
        if forwarded_for:
            candidate = forwarded_for.split(",")[0].strip()
            try:
                ipaddress.ip_address(candidate)
                return candidate
            except ValueError:
                pass
    if request.client and request.client.host:
        return request.client.host
    return "unknown"


class SlidingWindowRateLimiter:
    """Thread-safe in-memory sliding-window rate limiter."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._buckets: Dict[Tuple[str, str], Deque[float]] = {}
        self._last_cleanup = time.monotonic()

    def reset(self) -> None:
        with self._lock:
            self._buckets.clear()
            self._last_cleanup = time.monotonic()

    def check(
        self,
        bucket: str,
        client_ip: str,
        limit: int,
        window_seconds: int,
    ) -> Tuple[bool, int, int]:
        """Record a hit if allowed. Returns (allowed, remaining, retry_after)."""
        now = time.monotonic()
        cutoff = now - window_seconds
        key = (bucket, client_ip)

        with self._lock:
            # Periodically prune stale buckets to keep memory bounded.
            if now - self._last_cleanup >= window_seconds:
                stale_keys = [
                    k
                    for k, q in self._buckets.items()
                    if not q or q[-1] <= cutoff
                ]
                for k in stale_keys:
                    del self._buckets[k]
                self._last_cleanup = now

            timestamps = self._buckets.setdefault(key, deque())
            while timestamps and timestamps[0] <= cutoff:
                timestamps.popleft()

            if len(timestamps) >= limit:
                retry_after = max(
                    1, math.ceil(window_seconds - (now - timestamps[0]))
                )
                return False, 0, retry_after

            timestamps.append(now)
            remaining = max(0, limit - len(timestamps))
            return True, remaining, 0


rate_limiter = SlidingWindowRateLimiter()


def rate_limit(
    bucket: str,
    limit_getter: Callable[[], int] | int,
) -> Callable[[Request], None]:
    """Build a FastAPI dependency that enforces per-IP rate limits."""

    def _dependency(request: Request) -> None:
        if not settings.RATE_LIMIT_ENABLED:
            return
        limit = limit_getter() if callable(limit_getter) else limit_getter
        window = settings.RATE_LIMIT_WINDOW_SECONDS
        client_ip = get_client_ip(request)
        allowed, _, retry_after = rate_limiter.check(
            bucket=bucket,
            client_ip=client_ip,
            limit=limit,
            window_seconds=window,
        )
        if not allowed:
            raise RateLimitExceededException(
                retry_after=retry_after,
                limit=limit,
            )

    return _dependency


class RequestSizeLimitMiddleware:
    """ASGI middleware rejecting HTTP request bodies exceeding max_bytes."""

    def __init__(
        self,
        app: ASGIApp,
        max_bytes: int | None = None,
    ) -> None:
        self.app = app
        self.max_bytes = max_bytes

    async def __call__(
        self, scope: Scope, receive: Receive, send: Send
    ) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        limit = (
            self.max_bytes
            if self.max_bytes is not None
            else settings.MAX_REQUEST_BODY_BYTES
        )

        for name, value in scope.get("headers", []):
            if name.lower() == b"content-length":
                try:
                    content_length = int(value.decode("latin1"))
                except ValueError:
                    content_length = 0
                if content_length > limit:
                    await self._send_too_large(send, limit)
                    return

        method = (scope.get("method") or "GET").upper()
        if method in ("GET", "HEAD", "OPTIONS", "DELETE"):
            await self.app(scope, receive, send)
            return

        chunks = []
        received_bytes = 0
        while True:
            message = await receive()
            if message["type"] == "http.disconnect":
                return
            if message["type"] == "http.request":
                chunk = message.get("body", b"")
                received_bytes += len(chunk)
                if received_bytes > limit:
                    await self._send_too_large(send, limit)
                    return
                chunks.append(chunk)
                if not message.get("more_body", False):
                    break

        full_body = b"".join(chunks)
        sent_body = False

        async def replay_receive() -> Message:
            nonlocal sent_body
            if not sent_body:
                sent_body = True
                return {
                    "type": "http.request",
                    "body": full_body,
                    "more_body": False,
                }
            return await receive()

        await self.app(scope, replay_receive, send)

    @staticmethod
    async def _send_too_large(send: Send, limit: int) -> None:
        body = json.dumps(
            {
                "success": False,
                "error": {
                    "code": "PAYLOAD_TOO_LARGE",
                    "message": (
                        f"Tamanho máximo da requisição excedido ({limit} bytes)."
                    ),
                },
            }
        ).encode("utf-8")
        await send(
            {
                "type": "http.response.start",
                "status": 413,
                "headers": [
                    (b"content-type", b"application/json"),
                    (b"content-length", str(len(body)).encode("latin1")),
                ],
            }
        )
        await send({"type": "http.response.body", "body": body})


class SecurityHeadersMiddleware:
    """ASGI middleware adding defensive HTTP security headers."""

    _SECURITY_HEADERS = (
        (b"x-content-type-options", b"nosniff"),
        (b"x-frame-options", b"DENY"),
        (b"referrer-policy", b"no-referrer"),
        (
            b"permissions-policy",
            b"geolocation=(), microphone=(), camera=()",
        ),
    )

    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(
        self, scope: Scope, receive: Receive, send: Send
    ) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        async def send_with_headers(message: Message) -> None:
            if message["type"] == "http.response.start":
                headers = list(message.get("headers", []))
                existing = {k.lower() for k, _ in headers}
                for key, val in self._SECURITY_HEADERS:
                    if key not in existing:
                        headers.append((key, val))
                message = {**message, "headers": headers}
            await send(message)

        await self.app(scope, receive, send_with_headers)
