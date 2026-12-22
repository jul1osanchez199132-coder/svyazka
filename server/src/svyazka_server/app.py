"""HTTP layer of the relay server."""

import argparse
import hmac
import json
import logging
import os
import secrets
import ssl
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import cast
from urllib.parse import parse_qs, unquote, urlsplit

from svyazka_server.store import MAX_FILE, BadRequest, Store

log = logging.getLogger("svyazka")
MAX_JSON = 64 * 1024


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, address: tuple[str, int], store: Store, invite: str) -> None:
        self.store = store
        self.invite = invite
        super().__init__(address, Handler)


class Handler(BaseHTTPRequestHandler):
    timeout = 60  # drop clients that stall mid-request

    @property
    def app(self) -> Server:
        return cast(Server, self.server)

    def log_message(self, format: str, *args: object) -> None:
        log.debug(format, *args)

    def _reply(self, status: int, body: bytes, content_type: str = "application/json") -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)

    def _json(self, status: int, value: object) -> None:
        self._reply(status, json.dumps(value, ensure_ascii=False).encode())

    def _body(self, limit: int) -> bytes | None:
        try:
            length = int(self.headers.get("Content-Length", ""))
        except ValueError:
            length = -1
        if not 0 <= length <= limit:
            self._json(413 if length > limit else 400, {"error": "bad length"})
            return None
        return self.rfile.read(length)

    def _object(self) -> dict[str, object] | None:
        raw = self._body(MAX_JSON)
        if raw is None:
            return None
        value = json.loads(raw)
        if not isinstance(value, dict):
            raise BadRequest("expected an object")
        return value

    def _user(self) -> str | None:
        scheme, _, token = self.headers.get("Authorization", "").partition(" ")
        user = self.app.store.authenticate(token) if scheme == "Bearer" and token else None
        if user is None:
            self._json(401, {"error": "unauthorized"})
        return user

    def do_GET(self) -> None:
        self._guard(self._get)

    def do_POST(self) -> None:
        self._guard(self._post)

    def _guard(self, action) -> None:
        try:
            action(urlsplit(self.path))
        except (BadRequest, ValueError, OverflowError) as error:
            self._json(400, {"error": str(error)})
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            log.debug("client went away")
        except Exception:
            log.exception("request failed")
            self._json(500, {"error": "internal"})

    def _get(self, url) -> None:
        user = self._user()
        if user is None:
            return
        store = self.app.store
        if url.path == "/users":
            self._json(200, store.users())
        elif url.path == "/events":
            after = int(parse_qs(url.query).get("after", ["0"])[0])
            self._json(200, store.events(user, after))
        elif url.path.startswith("/files/"):
            info = store.load_file(user, url.path.removeprefix("/files/"))
            if info is None:
                self._json(404, {"error": "not found"})
            else:
                self._reply(200, info.data, "application/octet-stream")
        else:
            self._json(404, {"error": "not found"})

    def _post(self, url) -> None:
        store = self.app.store
        if url.path == "/register":
            data = self._object()
            if data is None:
                return
            if not hmac.compare_digest(str(data.get("invite", "")).encode(), self.app.invite.encode()):
                self._json(403, {"error": "wrong invite code"})
                return
            self._json(200, store.register(data.get("name"), data.get("role")))
            return
        user = self._user()
        if user is None:
            return
        if url.path == "/events":
            data = self._object()
            if data is not None:
                store.add_event(user, data)
                self._json(200, {"ok": True})
        elif url.path == "/files":
            data = self._body(MAX_FILE)
            if data is not None:
                file_id = store.save_file(
                    user,
                    self.headers.get("X-Recipient", ""),
                    unquote(self.headers.get("X-File-Name", "")),
                    self.headers.get("Content-Type", "application/octet-stream"),
                    data,
                )
                self._json(200, {"id": file_id})
        else:
            self._json(404, {"error": "not found"})


def main() -> None:
    parser = argparse.ArgumentParser(description="Svyazka relay server")
    parser.add_argument("--host", default="127.0.0.1", help="use 0.0.0.0 to accept phones on your network")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--data", type=Path, default=Path("data"))
    parser.add_argument("--cert", type=Path, help="TLS certificate (enables HTTPS)")
    parser.add_argument("--key", type=Path)
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(message)s")

    invite = os.environ.get("SVYAZKA_INVITE") or secrets.token_urlsafe(9)
    server = Server((args.host, args.port), Store(args.data), invite)
    scheme = "http"
    if args.cert:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(args.cert, args.key)
        server.socket = context.wrap_socket(server.socket, server_side=True)
        scheme = "https"
    log.info("Listening on %s://%s:%s", scheme, args.host, args.port)
    log.info("Invite code: %s", invite)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        log.info("Stopped")
