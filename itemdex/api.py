"""A small Battle.net Game Data API client (standard library only).

OAuth client-credentials token, a rate limiter that stays under Blizzard's limits
(100 requests/second and 36,000/hour per client), retries, gzip, and
If-Modified-Since so unchanged auction snapshots cost almost nothing.
"""
from __future__ import annotations

import base64
import collections
import gzip
import json
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any

USER_AGENT = "Itemdex/0.1 (python-urllib)"


class ApiError(RuntimeError):
    pass


class NotFound(ApiError):
    pass


class AuthError(ApiError):
    pass


@dataclass
class Response:
    status: int
    data: Any
    headers: Any  # http.client.HTTPMessage: .get() is case-insensitive

    @property
    def last_modified(self) -> str | None:
        return self.headers.get("Last-Modified") if self.headers is not None else None


class RateLimiter:
    def __init__(self, per_second: float = 50, per_hour: int = 34_000):
        self._lock = threading.Lock()
        self._interval = 1.0 / per_second
        self._next = 0.0
        self._per_hour = per_hour
        self._recent: collections.deque[float] = collections.deque()

    def acquire(self) -> None:
        while True:
            with self._lock:
                now = time.monotonic()
                while self._recent and now - self._recent[0] >= 3600:
                    self._recent.popleft()
                if len(self._recent) >= self._per_hour:
                    wait = 3600 - (now - self._recent[0])
                elif now < self._next:
                    wait = self._next - now
                else:
                    self._next = now + self._interval
                    self._recent.append(now)
                    return
            time.sleep(min(max(wait, 0.001), 60))


def endpoints(region: str) -> tuple[str, str]:
    """(API base URL, OAuth token URL) for a region."""
    if region == "cn":
        return "https://gateway.battlenet.com.cn", "https://oauth.battlenet.com.cn/token"
    return f"https://{region}.api.blizzard.com", "https://oauth.battle.net/token"


def _retry_after(headers, attempt: int) -> float:
    value = headers.get("Retry-After") if headers is not None else None
    try:
        return min(120.0, max(1.0, float(value)))
    except (TypeError, ValueError):
        return min(60.0, 2.0 ** attempt)


class BlizzardAPI:
    def __init__(self, client_id: str, client_secret: str, region: str = "us", locale: str = "en_US",
                 dynamic_ns: str | None = None, static_ns: str | None = None,
                 limiter: RateLimiter | None = None):
        if not client_id or not client_secret:
            raise AuthError(
                "BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET are not set. Create a client at "
                "https://develop.battle.net/access/clients and put both values in .env (see .env.example), "
                "or on a host such as Railway, in the service's variables."
            )
        self.client_id = client_id
        self.client_secret = client_secret
        self.region = region
        self.locale = locale
        self.ns_dynamic = dynamic_ns or f"dynamic-{region}"
        self.ns_static = static_ns or f"static-{region}"
        self.static_fallbacks: list[str] = []  # tried in order when an item 404s in ns_static
        self.base, self.token_url = endpoints(region)
        self.limiter = limiter or RateLimiter()
        self.requests = 0
        self._token: str | None = None
        self._token_expires = 0.0
        self._token_lock = threading.Lock()

    @classmethod
    def from_settings(cls, settings) -> "BlizzardAPI":
        api = cls(settings.client_id, settings.client_secret, settings.region, settings.locale,
                  settings.namespace("dynamic"), settings.namespace("static"))
        api.static_fallbacks = settings.static_namespaces()[1:]
        return api

    def token(self, refresh: bool = False) -> str:
        with self._token_lock:
            if self._token and not refresh and time.time() < self._token_expires - 300:
                return self._token
            body = urllib.parse.urlencode({"grant_type": "client_credentials"}).encode()
            req = urllib.request.Request(self.token_url, data=body, method="POST")
            basic = base64.b64encode(f"{self.client_id}:{self.client_secret}".encode()).decode()
            req.add_header("Authorization", f"Basic {basic}")
            req.add_header("Content-Type", "application/x-www-form-urlencoded")
            req.add_header("User-Agent", USER_AGENT)
            try:
                with urllib.request.urlopen(req, timeout=30) as resp:
                    payload = json.loads(resp.read())
            except urllib.error.HTTPError as e:
                if e.code in (400, 401, 403):
                    raise AuthError(
                        f"Battle.net rejected the client credentials (HTTP {e.code}). "
                        "Check BLIZZARD_CLIENT_ID and BLIZZARD_CLIENT_SECRET in .env."
                    ) from None
                raise ApiError(f"token request failed: HTTP {e.code}") from None
            except urllib.error.URLError as e:
                raise ApiError(f"could not reach {self.token_url}: {e.reason}") from None
            self._token = payload["access_token"]
            self._token_expires = time.time() + float(payload.get("expires_in", 3600))
            return self._token

    def get(self, path: str, namespace: str, params: dict | None = None, *,
            if_modified_since: str | None = None, timeout: float = 60,
            localized: bool = True, retries: int = 5) -> Response:
        query = {"namespace": namespace}
        if localized and self.locale:
            query["locale"] = self.locale
        if params:
            query.update(params)
        url = f"{self.base}{path}?{urllib.parse.urlencode(query, safe='[],:')}"
        last_error = None
        for attempt in range(retries):
            self.limiter.acquire()
            self.requests += 1
            req = urllib.request.Request(url)
            req.add_header("Authorization", f"Bearer {self.token()}")
            req.add_header("Accept-Encoding", "gzip")
            req.add_header("User-Agent", USER_AGENT)
            if if_modified_since:
                req.add_header("If-Modified-Since", if_modified_since)
            try:
                with urllib.request.urlopen(req, timeout=timeout) as resp:
                    raw = resp.read()
                    if (resp.headers.get("Content-Encoding") or "").lower() == "gzip":
                        raw = gzip.decompress(raw)
                    return Response(resp.status, json.loads(raw) if raw else None, resp.headers)
            except urllib.error.HTTPError as e:
                if e.code == 304:
                    return Response(304, None, e.headers)
                if e.code == 404:
                    raise NotFound(f"404 {path}") from None
                if e.code == 401 and attempt == 0:
                    self.token(refresh=True)
                    continue
                if e.code in (429, 500, 502, 503, 504):
                    last_error = f"HTTP {e.code}"
                    time.sleep(_retry_after(e.headers, attempt))
                    continue
                detail = e.read()[:300].decode("utf-8", "replace")
                raise ApiError(f"HTTP {e.code} for {path}: {detail}") from None
            except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
                last_error = str(getattr(e, "reason", e))
                time.sleep(min(30.0, 2.0 ** attempt))
        raise ApiError(f"giving up on {path} after {retries} attempts ({last_error})")

    def dynamic(self, path: str, **kwargs) -> Response:
        return self.get(path, self.ns_dynamic, **kwargs)

    def static(self, path: str, **kwargs) -> Response:
        return self.get(path, self.ns_static, **kwargs)
