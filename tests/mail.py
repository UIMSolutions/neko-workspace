"""Run after building Workspace with a sibling neko-services checkout."""
from contextlib import contextmanager
from http.client import HTTPConnection
from http.cookies import SimpleCookie
from pathlib import Path
from urllib.parse import urlencode
import os, re, secrets, socket, subprocess, sys, tempfile, time

root = Path(__file__).resolve().parents[1]
adapter = root.parent / "neko-services/connectivity/maildir/folders.py"
password = secrets.token_urlsafe(22)


@contextmanager
def serve(work, raw=""):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env = dict(PATH=os.environ["PATH"], NEKO_BIND="127.0.0.1", NEKO_PORT=str(port),
               NEKO_DB="test.db", NEKO_MAIL_INSTANCE="lab", NEKO_MAIL_FOLDERS=raw)
    proc = subprocess.Popen([root / "neko-workspace"], cwd=work, env=env, stdout=subprocess.DEVNULL)
    try:
        for _ in range(120):
            assert proc.poll() is None
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=.2):
                    break
            except OSError:
                time.sleep(.1)
        yield port
    finally:
        proc.terminate()
        proc.wait(timeout=10)


def request(path, cookies, data=None):
    conn = HTTPConnection("127.0.0.1", port, timeout=5)
    headers = {"Cookie": "; ".join(v.OutputString(attrs=[]) for v in cookies.values()),
               "Content-Type": "application/x-www-form-urlencoded"}
    conn.request("POST" if data else "GET", path, urlencode(data) if data else None, headers)
    res = conn.getresponse()
    for key, value in res.getheaders():
        if key.lower() == "set-cookie":
            cookies.load(value)
    body = res.read()
    conn.close()
    return res, body


def session(path, name):
    cookies = SimpleCookie()
    _, body = request(path, cookies)
    token = re.search(rb'name="csrf" value="([^"]+)"', body)[1].decode()
    res, _ = request(path, cookies, dict(username=name, password=password, csrf=token))
    assert res.status == 303, res.status
    return cookies


with tempfile.TemporaryDirectory() as work:
    with serve(work) as port:
        session("/register", "firstadmin")
        session("/register", "alice")
    box = Path(work) / "mail"
    for folder in ("cur", "new", ".Sent/cur", ".Sent/new"):
        (box / folder).mkdir(parents=True)
    (box / "new/private").write_text("sensitive content")
    raw = subprocess.check_output([sys.executable, adapter, box, "lab", "alice"], text=True)
    with serve(work, raw) as port:
        for suffix in ("", "/"):
            res, _ = request("/apps/emails" + suffix + "?owner=other", SimpleCookie())
            assert res.status == 302 and res.getheader("Location") == "/mail"
        assert request("/mail", SimpleCookie())[0].status == 303
        admin = session("/login", "firstadmin")
        assert request("/mail?owner=alice", admin)[0].status == 404
        assert b'href="/mail"' not in request("/", admin)[1]
        alice = session("/login", "alice")
        res, body = request("/mail", alice)
        assert res.status == 200 and res.getheader("Cache-Control") == "no-store"
        assert b"Posteingang</th><td>1" in body and b"Gesendet</th><td>0" in body
        assert b"sensitive content" not in body and b'href="/mail"' in body
print("Mailbox isolation and counts passed")
