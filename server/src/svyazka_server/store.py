"""SQLite storage. One connection guarded by a lock is enough for a small team."""

import hashlib
import json
import secrets
import sqlite3
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

MAX_FILE = 25 * 1024 * 1024
MAX_TEXT = 8000
ONLINE_WINDOW = 15.0
EVENT_TYPES = frozenset({"message", "edit", "delete", "read", "reaction"})

SCHEMA = """
CREATE TABLE IF NOT EXISTS users(
    id TEXT PRIMARY KEY, token TEXT UNIQUE NOT NULL, name TEXT NOT NULL, role TEXT NOT NULL,
    last_seen REAL NOT NULL);
CREATE TABLE IF NOT EXISTS files(
    id TEXT PRIMARY KEY, owner TEXT NOT NULL, recipient TEXT NOT NULL, name TEXT NOT NULL,
    mime TEXT NOT NULL, size INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS events(
    seq INTEGER PRIMARY KEY AUTOINCREMENT, sender TEXT NOT NULL, recipient TEXT NOT NULL,
    type TEXT NOT NULL, message_id TEXT NOT NULL, body TEXT NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS one_message ON events(sender, message_id) WHERE type = 'message';
CREATE INDEX IF NOT EXISTS inbox ON events(recipient, seq);
"""


class BadRequest(Exception):
    """The request is invalid and repeating it will not help."""


@dataclass(frozen=True)
class FileInfo:
    name: str
    mime: str
    data: bytes


def _digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def _text(value: object, limit: int, *, required: bool = False) -> str:
    if value is None and not required:
        return ""
    if not isinstance(value, str) or len(value) > limit or (required and not value.strip()):
        raise BadRequest("invalid text field")
    return value


class Store:
    def __init__(self, directory: Path) -> None:
        self.files = directory / "files"
        self.files.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._db = sqlite3.connect(directory / "svyazka.db", check_same_thread=False)
        self._db.executescript(SCHEMA)

    def close(self) -> None:
        self._db.close()

    def register(self, name: object, role: object) -> dict[str, str]:
        clean = _text(name, 64, required=True).strip()
        user_id, token = "u_" + secrets.token_hex(8), secrets.token_hex(32)
        with self._lock, self._db:
            self._db.execute(
                "INSERT INTO users VALUES (?, ?, ?, ?, ?)",
                (user_id, _digest(token), clean, _text(role, 64), time.time()),
            )
        return {"userId": user_id, "token": token}

    def authenticate(self, token: str) -> str | None:
        with self._lock, self._db:
            row = self._db.execute("SELECT id FROM users WHERE token = ?", (_digest(token),)).fetchone()
            if row is None:
                return None
            self._db.execute("UPDATE users SET last_seen = ? WHERE id = ?", (time.time(), row[0]))
        return str(row[0])

    def users(self) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._db.execute("SELECT id, name, role, last_seen FROM users ORDER BY name").fetchall()
        now = time.time()
        return [
            {"id": i, "name": n, "role": r, "online": now - seen < ONLINE_WINDOW, "lastSeen": seen}
            for i, n, r, seen in rows
        ]

    def _require_user(self, user_id: str) -> None:
        if self._db.execute("SELECT 1 FROM users WHERE id = ?", (user_id,)).fetchone() is None:
            raise BadRequest("unknown recipient")

    def save_file(self, owner: str, recipient: str, name: str, mime: str, data: bytes) -> str:
        if not name or len(name) > 255 or len(mime) > 120 or len(data) > MAX_FILE:
            raise BadRequest("invalid file")
        file_id = secrets.token_hex(16)
        with self._lock, self._db:
            self._require_user(recipient)
            (self.files / file_id).write_bytes(data)
            self._db.execute(
                "INSERT INTO files VALUES (?, ?, ?, ?, ?, ?)",
                (file_id, owner, recipient, name, mime, len(data)),
            )
        return file_id

    def load_file(self, user_id: str, file_id: str) -> FileInfo | None:
        with self._lock:
            row = self._db.execute(
                "SELECT name, mime FROM files WHERE id = ? AND (owner = ? OR recipient = ?)",
                (file_id, user_id, user_id),
            ).fetchone()
        if row is None or not (self.files / file_id).is_file():
            return None
        # file_id is known to be one we generated, so the path cannot escape the directory.
        return FileInfo(name=row[0], mime=row[1], data=(self.files / file_id).read_bytes())

    def add_event(self, sender: str, event: object) -> None:
        if not isinstance(event, dict):
            raise BadRequest("event must be an object")
        kind = event.get("type")
        if kind not in EVENT_TYPES:
            raise BadRequest("unknown event type")
        recipient = _text(event.get("to"), 64, required=True)
        message_id = _text(event.get("messageId"), 64, required=True)
        body: dict[str, Any] = {
            "from": sender,
            "to": recipient,
            "type": kind,
            "messageId": message_id,
            "ts": time.time(),
        }
        if kind in ("message", "edit"):
            body["text"] = _text(event.get("text"), MAX_TEXT)
        if kind == "message" and event.get("replyTo") is not None:
            body["replyTo"] = _text(event.get("replyTo"), 64)
        if kind == "reaction":
            body["emoji"] = _text(event.get("emoji"), 16)
        if recipient == sender:
            raise BadRequest("cannot write to yourself")
        with self._lock, self._db:
            self._require_user(recipient)
            file = event.get("file")
            if kind == "message" and file is not None:
                body["file"] = self._describe_file(sender, recipient, file)
            # A retried message is silently ignored thanks to the unique index.
            self._db.execute(
                "INSERT OR IGNORE INTO events(sender, recipient, type, message_id, body) VALUES (?,?,?,?,?)",
                (sender, recipient, kind, message_id, json.dumps(body, ensure_ascii=False)),
            )

    def _describe_file(self, sender: str, recipient: str, file: object) -> dict[str, Any]:
        file_id = file.get("id") if isinstance(file, dict) else None
        row = self._db.execute(
            "SELECT name, mime, size FROM files WHERE id = ? AND owner = ? AND recipient = ?",
            (str(file_id), sender, recipient),
        ).fetchone()
        if row is None:
            raise BadRequest("unknown file")
        return {"id": file_id, "name": row[0], "mime": row[1], "size": row[2]}

    def events(self, user_id: str, after: int) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._db.execute(
                "SELECT seq, body FROM events WHERE recipient = ? AND seq > ? ORDER BY seq LIMIT 100",
                (user_id, after),
            ).fetchall()
        return [{"seq": seq, **json.loads(body)} for seq, body in rows]
