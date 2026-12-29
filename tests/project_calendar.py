"""Cross-repository browser test. Requires both server builds and Python Playwright."""
from contextlib import contextmanager
from http.client import HTTPConnection
from pathlib import Path
from urllib.parse import urlsplit
import os
import secrets
import socket
import subprocess
import tempfile
import time

from playwright.sync_api import sync_playwright, expect

workspace = Path(__file__).resolve().parents[1]
projects = Path(os.environ.get("PROJECTS_ROOT", workspace.parent / "neko-projects")).resolve()
wiki = "https://workspace.neko.test"
tracker = "https://projects.neko.test"
password = secrets.token_urlsafe(24)


@contextmanager
def serve(root, **settings):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryDirectory() as work:
        env = dict(PATH=os.environ["PATH"], NEKO_BIND="127.0.0.1", NEKO_PORT=str(port),
                   NEKO_DB=str(Path(work) / "test.db"), **settings)
        proc = subprocess.Popen([root / root.name], cwd=work, env=env, stdout=subprocess.DEVNULL)
        try:
            for _ in range(150):
                if proc.poll() is not None:
                    raise RuntimeError("Server exited")
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=.2):
                        break
                except OSError:
                    time.sleep(.1)
            else:
                raise TimeoutError("Server startup")
            yield port
        finally:
            proc.terminate()
            proc.wait(timeout=10)


def test_calendar(browser, ports, zone):
    # Simulate the two TLS front doors. Only loopback receives requests.
    offline = False

    def proxy(route):
        req = route.request
        url = urlsplit(req.url)
        port = ports.get("https://" + url.netloc)
        if not port or (offline and url.path == "/api/me/calendar"):
            return route.abort()
        conn = HTTPConnection("127.0.0.1", port, timeout=10)
        try:
            headers = {k: v for k, v in req.all_headers().items()
                       if k in ("cookie", "content-type", "accept-language")}
            conn.request(req.method, url.path + ("?" + url.query if url.query else ""),
                         req.post_data_buffer, headers)
            res = conn.getresponse()
            fields = {k: v for k, v in res.getheaders()
                      if k.lower() not in ("connection", "transfer-encoding", "content-length")}
            route.fulfill(status=res.status, headers=fields, body=res.read())
        finally:
            conn.close()

    ctx = browser.new_context(timezone_id=zone, locale="de-DE")
    ctx.route("**/*", proxy)
    page = ctx.new_page()
    # Browser interception does not handle a redirect chain. Verify redirects separately.
    for path in ("/apps/calendar", "/apps/calendar/"):
        conn = HTTPConnection("127.0.0.1", ports[wiki], timeout=5)
        conn.request("GET", path + "?origin=https://invalid.test")
        res = conn.getresponse()
        assert res.status == 302 and res.getheader("Location") == "/calendar"
        conn.close()
    conn = HTTPConnection("127.0.0.1", ports[wiki], timeout=5)
    conn.request("GET", "/calendar")
    res = conn.getresponse()
    assert res.status == 303 and res.getheader("Location").startswith("/login?back=")
    conn.close()
    page.goto(wiki + "/register")
    page.fill("#u", "workspace" + secrets.token_hex(4))
    page.fill("#p", password)
    page.evaluate("""async () => {
      const form = document.querySelector('form[action="/register"]');
      await fetch('/register', {method:'POST', body:new URLSearchParams(new FormData(form)), redirect:'manual'});
    }""")
    page.goto(wiki + "/calendar")
    frame = page.frame_locator('iframe[title="Projektkalender"]')
    expect(frame.locator("#status")).to_contain_text("anmelden")

    user = ctx.new_page()
    user.goto(tracker + "/calendar")
    def api(path, body=None):
        return user.evaluate("""async ([path, data]) => {
          const r = await fetch('/api/' + path, data ? {method:'POST',
            headers:{'Content-Type':'application/json'},body:JSON.stringify(data)} : {});
          if (!r.ok) throw Error(path + ': ' + r.status);
          return r.status === 204 ? null : r.json();
        }""", [path, body])

    api("login", {"name": "admin", "password": password})
    name = "viewer" + secrets.token_hex(4)
    api("users", {"name": name, "password": password, "role": "viewer"})
    day = user.evaluate("""() => {const d = new Date();
      return d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-01'}""")
    title = "<b>Planning</b>"
    api("projects/1/issues", {"assignee": name, "title": title, "startDate": day,
                              "dueDate": day, "description": "private text"})
    api("projects/1/issues", {"assignee": name, "title": "No date"})
    assert all(row["title"] != title for row in api("me/calendar?user=" + name))
    api("logout", {})
    api("login", {"name": name, "password": password})
    entries = api("me/calendar?user=admin")
    assert len(entries) == 1 and set(entries[0]) == {"key", "title", "startDate", "dueDate"}
    user.close()
    page.reload()
    expect(frame.locator("time")).to_have_attribute("datetime", day)
    expect(frame.locator("li")).to_have_count(2)
    expect(frame.locator("li").first).to_contain_text(title)
    frame.locator("#next").click()
    expect(frame.locator("#status")).to_contain_text("Keine Termine")
    frame.locator("#previous").click()
    expect(frame.locator("li")).to_have_count(2)
    offline = True
    frame.locator("#reload").click()
    expect(frame.locator("#status")).to_contain_text("nicht verfügbar")
    expect(frame.locator("li")).to_have_count(0)
    offline = False
    frame.locator("#reload").click()
    expect(frame.locator("li")).to_have_count(2)
    ctx.clear_cookies(domain="projects.neko.test")
    frame.locator("#reload").click()
    expect(frame.locator("#status")).to_contain_text("anmelden")
    expect(frame.locator("li")).to_have_count(0)
    ctx.close()


if __name__ == "__main__":
    with serve(workspace, NEKO_PROJECTS_ORIGIN=tracker) as w, serve(
        projects, NEKO_WORKSPACE_ORIGIN=wiki, NEKO_PUBLIC=str(projects / "public"),
        NEKO_ADMIN_PASSWORD=password
    ) as p, sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM_PATH"))
        for zone in ("America/Los_Angeles", "Pacific/Kiritimati"):
            test_calendar(browser, {wiki: w, tracker: p}, zone)
            print(zone, "passed")
        browser.close()
