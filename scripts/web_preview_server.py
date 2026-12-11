"""Serve the XY-CAR Web build and its fixed same-origin API routes."""

import argparse
import json
import re
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path, PurePosixPath
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

APP_PATH = "/v1/apps/xy_car_app"
COOKIE = "__Host-app-session-xy_car_app"
AUTH = re.compile(rf"/api{APP_PATH}/auth/browser/(bootstrap|login|restore|logout)")
CONFIG_PATHS = {f"/api{APP_PATH}/client-config", "/api/v1/client-config"}
STATION_WRITES = {f"/api{APP_PATH}/station/mission"}
STATION_READS = STATION_WRITES | {f"/api{APP_PATH}/station/missions", f"/api{APP_PATH}/capabilities", f"/api{APP_PATH}/datasets"}
SYNC_WRITES = {f"/api{APP_PATH}/sync/credentials", f"/api{APP_PATH}/sync/upload"}
ASSISTANT_PATH = f"/api{APP_PATH}/ai/agent"
ASSISTANT_MODELS = f"{ASSISTANT_PATH}/models"
ASSISTANT_READ = re.compile(rf"{ASSISTANT_PATH}/(?:health|[A-Za-z0-9_-]{{1,100}}(?:/runs/[A-Za-z0-9_-]{{1,100}})?)")
ASSISTANT_CANCEL = re.compile(rf"{ASSISTANT_PATH}/[A-Za-z0-9_-]{{1,100}}/runs/[A-Za-z0-9_-]{{1,100}}/cancel")
ASSISTANT_DELETE = re.compile(rf"{ASSISTANT_PATH}/[A-Za-z0-9_-]{{1,100}}")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def parse_upstream(value):
    url = urlsplit(value)
    local = url.hostname in {"127.0.0.1", "localhost", "::1"}
    if (url.scheme != "https" and not (local and url.scheme == "http")) or (
        not url.hostname or url.username or url.password or url.query or url.fragment
        or url.path not in ("", "/")
    ):
        raise ValueError("API upstream must be an HTTPS or loopback HTTP origin")
    return value.rstrip("/")


class PreviewHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, api_upstream, **kwargs):
        self.api_upstream = api_upstream
        super().__init__(*args, **kwargs)

    def end_headers(self):
        self.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        self.send_header('Cross-Origin-Embedder-Policy', 'require-corp')
        if self.command in ("GET", "HEAD") and not self.path.startswith("/api/"):
            # Flutter uses stable asset URLs across builds.
            self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def send_head(self):
        path = urlsplit(self.path).path
        parts = PurePosixPath(path).parts
        if (
            len(parts) > 1
            and parts[1] not in {"api", "assets", "canvaskit", "icons", "powersync"}
            and not PurePosixPath(path).suffix
            and not Path(self.translate_path(self.path)).exists()
        ):
            self.path = "/index.html"
        return super().send_head()

    def _reject(self, status, message):
        self._reply(status, [("Content-Type", "application/json")], json.dumps({"detail": message}).encode())

    def _reply(self, status, headers, body):
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _proxy(self, target, data=None, *, station=False, assistant=False, sync=False):
        headers = {"X-App-ID": "xy_car_app"}
        if station and (authorization := self.headers.get("Authorization")):
            headers["Authorization"] = authorization
        if assistant:
            headers["Accept"] = "text/event-stream"
            headers["Accept-Encoding"] = "identity"
        if sync:
            headers['Accept'] = self.headers.get('Accept', 'application/json')
            headers['Accept-Encoding'] = 'identity'
        if data is not None or self.command == "DELETE":
            host = self.headers.get("Host")
            allowed = {f"{name}:{self.server.server_port}" for name in ("127.0.0.1", "localhost")}
            if host not in allowed or self.headers.get("Origin") != f"http://{host}":
                return self._reject(403, "invalid_origin")
            if data is not None:
                headers["Content-Type"] = "application/json"
            headers["Origin"] = self.headers["Origin"]
            if not station:
                if csrf := self.headers.get("X-CSRF-Token"):
                    headers["X-CSRF-Token"] = csrf
                for field in self.headers.get("Cookie", "").split(";"):
                    if field.strip().startswith(f"{COOKIE}="):
                        headers["Cookie"] = field.strip()
                        break
        request = Request(f"{self.api_upstream}{target}", data=data, headers=headers, method=self.command)
        opener = build_opener(NoRedirect())
        try:
            try:
                response = opener.open(request, timeout=130 if assistant else 90 if sync else 35)
            except HTTPError as error:
                response = error
            with response:
                if 300 <= response.status < 400:
                    return self._reject(502, "unexpected_upstream_redirect")
                if assistant and response.status == 200:
                    if response.headers.get_content_type() != "text/event-stream":
                        return self._reject(502, "assistant_stream_invalid")
                    return self._stream_assistant(response)
                if sync and response.status == 200:
                    return self._stream_assistant(response, sync=True)
                limit = (512 if ASSISTANT_READ.fullmatch(self.path) else 128) * 1024
                body = response.read(limit + 1)
                if len(body) > limit:
                    return self._reject(502, "upstream_response_too_large")
                forwarded = [("Content-Type", response.headers.get("Content-Type", "application/json"))]
                forwarded.extend(
                    ("Set-Cookie", value)
                    for value in response.headers.get_all("Set-Cookie", [])
                    if not station and value.startswith(f"{COOKIE}=")
                )
                self._reply(response.status, forwarded, body)
        except (URLError, TimeoutError, OSError):
            self._reject(502, "account_service_unavailable")

    def _stream_assistant(self, response, *, sync=False):
        self.close_connection = True
        try:
            self.send_response(200)
            self.send_header("Content-Type", response.headers.get('Content-Type', 'application/octet-stream') if sync else "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            remaining = None if sync else 4 * 1024 * 1024
            while (remaining is None or remaining > 0) and (chunk := response.read1(8192 if remaining is None else min(8192, remaining))):
                self.wfile.write(chunk)
                self.wfile.flush()
                if remaining is not None:
                    remaining -= len(chunk)
        except OSError:
            # The stream cannot be replaced with a second response after headers.
            pass

    def do_GET(self):
        if self.path.startswith('/api/powersync/'):
            return self._proxy(self.path.removeprefix('/api'), station=True, sync=True)
        if self.path == "/api/v1/vehicles":
            return self._proxy("/v1/vehicles")
        if self.path in CONFIG_PATHS:
            return self._proxy(f"{APP_PATH}/client-config")
        if (self.path == ASSISTANT_MODELS or ASSISTANT_READ.fullmatch(self.path)
                or self.path.partition("?")[0] in STATION_READS):
            return self._proxy(self.path.removeprefix("/api"), station=True)
        if self.path.startswith("/api/"):
            return self._reject(404, "unknown_api_route")
        return super().do_GET()

    def do_POST(self):
        sync = self.path.startswith('/api/powersync/')
        assistant = self.path == ASSISTANT_PATH
        station = (assistant or sync or ASSISTANT_CANCEL.fullmatch(self.path)
                   or self.path in STATION_WRITES or self.path in SYNC_WRITES)
        if not station and not AUTH.fullmatch(self.path):
            return self._reject(404, "unknown_api_route")
        if self.headers.get_content_type() != "application/json":
            return self._reject(415, "json_required")
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            return self._reject(400, "invalid_body_length")
        if not 0 < length <= (512 if sync or self.path in SYNC_WRITES else 128 if assistant else 32) * 1024:
            return self._reject(413, "invalid_body_length")
        self.connection.settimeout(10)
        body = self.rfile.read(length)
        if len(body) != length:
            return self._reject(400, "incomplete_body")
        return self._proxy(
            self.path.removeprefix("/api"), body, station=station, assistant=assistant, sync=sync
        )

    def do_DELETE(self):
        if not ASSISTANT_DELETE.fullmatch(self.path):
            return self._reject(404, "unknown_api_route")
        return self._proxy(self.path.removeprefix('/api'), station=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8089)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--api-upstream", type=parse_upstream, required=True)
    options = parser.parse_args()
    if not (options.directory / "index.html").is_file():
        parser.error("Build the Flutter Web output before starting the proxy")
    handler = partial(PreviewHandler, directory=str(options.directory), api_upstream=options.api_upstream)
    with ThreadingHTTPServer(("127.0.0.1", options.port), handler) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()
