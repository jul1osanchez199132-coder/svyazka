import json
import threading
import urllib.error
import urllib.request

import pytest

from svyazka_server.app import Server
from svyazka_server.store import Store


@pytest.fixture
def base(tmp_path):
    store = Store(tmp_path)
    server = Server(("127.0.0.1", 0), store, "code")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()
    server.server_close()
    store.close()


def call(base, path, token=None, body=None, raw=None, headers=None):
    data = raw if raw is not None else (None if body is None else json.dumps(body).encode())
    request = urllib.request.Request(base + path, data=data, headers=headers or {})
    if token:
        request.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            content = response.read()
            is_json = response.headers["Content-Type"] == "application/json"
            return response.status, json.loads(content) if is_json else content
    except urllib.error.HTTPError as error:
        return error.code, None


def join(base, name):
    return call(base, "/register", body={"invite": "code", "name": name, "role": ""})[1]


def test_registration_requires_invite_and_name(base):
    assert call(base, "/register", body={"invite": "no", "name": "a"})[0] == 403
    assert call(base, "/register", body={"invite": "привет", "name": "a"})[0] == 403
    assert call(base, "/register", body={"invite": "code", "name": " "})[0] == 400
    assert call(base, "/register", raw=b"[1]")[0] == 400
    assert call(base, "/users")[0] == 401
    assert call(base, "/users", token="junk")[0] == 401


def test_messages_are_private_validated_and_not_duplicated(base):
    a, b, c = (join(base, n) for n in "abc")
    event = {"to": b["userId"], "type": "message", "messageId": "m1", "text": "hi", "from": c["userId"]}
    for _ in range(2):
        assert call(base, "/events", a["token"], event)[0] == 200
    inbox = call(base, "/events?after=0", b["token"])[1]
    assert [(e["from"], e["text"]) for e in inbox] == [(a["userId"], "hi")]
    assert call(base, f"/events?after={inbox[0]['seq']}", b["token"])[1] == []
    assert call(base, "/events?after=0", c["token"])[1] == []
    assert call(base, "/events", a["token"], {**event, "type": "nuke"})[0] == 400
    assert call(base, "/events", a["token"], {**event, "to": a["userId"]})[0] == 400
    assert call(base, "/events", a["token"], {**event, "to": "nobody"})[0] == 400
    assert call(base, "/events", a["token"], {**event, "text": "x" * 9000})[0] == 400
    assert call(base, "/events?after=abc", a["token"])[0] == 400
    assert call(base, "/events?after=" + "9" * 40, a["token"])[0] == 400


def test_files_are_only_visible_to_participants(base):
    a, b, c = (join(base, n) for n in "abc")
    headers = {"X-Recipient": b["userId"], "X-File-Name": "%D1%8F.txt", "Content-Type": "text/plain"}
    status, uploaded = call(base, "/files", a["token"], raw=b"data", headers=headers)
    assert status == 200
    path = "/files/" + uploaded["id"]
    assert call(base, path, b["token"]) == (200, b"data")
    assert call(base, path, c["token"])[0] == 404
    assert call(base, "/files/..%2Fsvyazka.db", a["token"])[0] == 404
    stolen = {"to": a["userId"], "type": "message", "messageId": "m2", "file": {"id": uploaded["id"]}}
    assert call(base, "/events", c["token"], stolen)[0] == 400
    sent = {**stolen, "to": b["userId"]}
    assert call(base, "/events", a["token"], sent)[0] == 200
    assert call(base, "/events?after=0", b["token"])[1][0]["file"]["name"] == "я.txt"
