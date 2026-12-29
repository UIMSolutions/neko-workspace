"""Exercise a freshly built backend with isolated storage on loopback."""
from http.client import HTTPConnection
from pathlib import Path
import os
import socket
import subprocess
import tempfile
import time

binary = Path(__file__).resolve().parents[1] / "neko-workspace"
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]


def request(path):
    conn = HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        conn.request("GET", path)
        response = conn.getresponse()
        return response.status, response.getheader("Location"), response.read()
    finally:
        conn.close()


with tempfile.TemporaryDirectory() as work:
    env = dict(PATH=os.environ["PATH"], NEKO_BIND="127.0.0.1", NEKO_PORT=str(port),
               NEKO_DB=":memory:", NEKO_STORAGE=work)
    server = subprocess.Popen([binary], cwd=work, env=env, stdout=subprocess.DEVNULL)
    try:
        for _ in range(150):
            if server.poll() is not None:
                raise RuntimeError("Backend exited during startup")
            try:
                status, location, body = request("/")
                break
            except ConnectionRefusedError:
                time.sleep(.1)
        else:
            raise TimeoutError("Backend did not start")
        assert status == 200 and b"Spaces" in body
        assert b"/spaces/DEV" in body and b"/spaces/HR" not in body
        for suffix in ("", "/"):
            result = request("/apps/wiki" + suffix + "?next=/other")
            assert result[:2] == (302, "/"), result[:2]
        assert request("/apps/wiki/extra")[0] == 404
        assert b'href="/calendar"' not in body
        for suffix in ("", "/"):
            assert request("/apps/calendar" + suffix + "?origin=/other")[:2] == (302, "/calendar")
        assert request("/calendar")[0] == 303
    finally:
        server.terminate()
        server.wait(timeout=10)
print("wiki entry checks passed")
