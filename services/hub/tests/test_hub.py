import asyncio, base64, gzip, time, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest.mock import patch
import pytest
from fastapi.testclient import TestClient
import catalog, transport, hub, sessions


def encoded(value):
    return base64.b64encode(value.encode()).decode()


@pytest.fixture()
def client(tmp_path):
    codes = []
    app = hub.application(tmp_path, codes)
    with TestClient(app) as c:
        assert c.get("/v1/catalog").status_code == 401
        token = c.post("/v1/pair", json={"code": codes[0]}).json()["token"]
        assert c.post("/v1/pair", json={"code": codes[0]}).status_code == 401
        c.headers["authorization"] = "Bearer " + token
        yield c


def upload(c):
    now = time.time()
    stamp = lambda t: time.strftime("%Y%m%d%H%M%S +0000", time.gmtime(t))
    xml = f'<tv><programme channel="field" start="{stamp(now - 30)}" stop="{stamp(now + 180)}"><title>MLB: North vs South</title></programme></tv>'
    response = c.post(
        "/v1/admin/provider",
        json={
            "kind": "m3u",
            "file": encoded(
                '#EXTM3U\n#EXTINF:-1 tvg-id="field",Field TV\nhttps://example.org/private.m3u8?token=secret321'
            ),
            "xml": encoded(xml),
        },
    )
    assert response.status_code == 200, response.text
    return response.json()["id"]


def test_auth_import_and_revoke(client, tmp_path):
    c = client
    pid = upload(c)
    cat = c.get("/v1/catalog")
    assert "secret321" not in cat.text and "example.org" not in cat.text
    assert cat.json()["catalog"]["events"][0]["participants"] == ["North", "South"]
    assert c.get("/v1/admin/qr").content.find(b"<svg") >= 0
    assert (
        c.post(
            "/v1/admin/provider",
            json={},
            headers={"origin": "https://untrusted.invalid"},
        ).status_code
        == 403
    )
    assert b"secret321" not in (tmp_path / "hub.sqlite").read_bytes()
    code = c.post("/v1/admin/code", json={}).json()["code"]
    tv = c.post("/v1/pair", json={"code": code, "name": "TV"}).json()["token"]
    headers = {"authorization": "Bearer " + tv}
    assert c.get("/v1/admin/dashboard", headers=headers).status_code == 403
    cid = cat.json()["catalog"]["channels"][0]["id"]
    lease = c.post("/v1/lease", json={"id": cid}, headers=headers).json()
    assert c.post("/v1/lease", json={"id": cid}).status_code == 429
    assert c.post("/v1/release", json={"lease": lease["lease"]}).status_code == 200
    assert c.post("/v1/lease", json={"id": cid}).status_code == 429
    person = c.get("/v1/admin/dashboard").json()["clients"][-1]
    c.post("/v1/admin/revoke", json={"id": person["id"]})
    assert c.get("/v1/catalog", headers=headers).status_code == 401
    assert c.get("/" + lease["path"]).status_code == 410
    assert c.post("/v1/lease", json={"id": cid}).status_code == 200
    c.post("/v1/admin/change", json={"id": pid, "action": "delete"})
    assert not c.get("/v1/catalog").json()["catalog"]["channels"]


def test_safety(client):
    for address in (
        "http://169.254.169.254/a",
        "http://[::1]/",
        "file:///etc/passwd",
        "http://127.0.0.1:9090",
        "http://10.0.0.1",
        "http://user:pass@example.com",
    ):
        with pytest.raises(transport.Rejected):
            transport.destination(address)
    assert (
        transport.destination("http://10.0.0.2:8765", ("http", "10.0.0.2", 8765))
        == "10.0.0.2"
    )
    with patch("socket.getaddrinfo", return_value=[(2, 1, 6, "", ("192.168.4.3", 80))]):
        with pytest.raises(transport.Rejected):
            transport.destination("http://public.example")
    with pytest.raises(transport.Rejected):
        transport.unpack(gzip.compress(b"abc" * 1000), 25)
    with pytest.raises(Exception):
        list(
            catalog.xmltv(
                b'<!DOCTYPE tv [<!ENTITY x SYSTEM "file:///secret">]><tv>&x;</tv>', []
            )
        )
    with pytest.raises(transport.Rejected):
        transport.rewrite(b"<html>HTTP OK</html>", "https://a", str)
    with pytest.raises(transport.Rejected):
        transport.rewrite(b"#EXTM3U\n#EXTINF:1,\nfile:///secret", "https://a", str)
    assert client.post(
        "/v1/diagnostics",
        json={"events": "Source token private\nhttps://user:pass@test"},
    ).is_success
    assert "pass" not in client.get("/v1/admin/dashboard").text


class Fault(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        code = 200
        extra = {}
        if self.path == "/redirect":
            code = 302
            extra["Location"] = "http://127.0.0.1/private"
            data = b""
        elif self.path == "/live.m3u8":
            data = b'#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=AES-128,URI="key?secret=xyz"\n#EXTINF:4,\nfirst.ts?token=ABC\n'
        elif self.path == "/bad":
            data = b"<html>no video</html>"
            extra["Content-Type"] = "text/html"
        elif self.path == "/slow":
            time.sleep(0.12)
            data = b"ok"
        elif self.path[1:].isdigit():
            code = int(self.path[1:])
            extra["Retry-After"] = "65"
            data = b""
        elif self.headers.get("Range") == "bytes=1-2":
            data = b"BC"
            code = 206
            extra["Content-Range"] = "bytes 1-2/4"
        else:
            data = b"ABCD"
        self.send_response(code)
        for k, v in extra.items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


@pytest.fixture()
def faults():
    # Only the fixture hostname can route to this ephemeral listener.
    server = ThreadingHTTPServer(("127.0.0.1", 0), Fault)
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    check = transport.destination
    with patch(
        "transport.destination",
        side_effect=lambda u, l: (
            "127.0.0.1" if transport.origin(u)[1] == "fault.test" else check(u, l)
        ),
    ):
        yield f"http://fault.test:{server.server_port}"
    server.shutdown()
    server.server_close()


def test_relay(client, faults):
    c = client
    assert c.post(
        "/v1/admin/provider", json={"kind": "direct", "url": faults + "/live.m3u8"}
    ).is_success
    cid = c.get("/v1/catalog").json()["catalog"]["channels"][0]["id"]
    res = c.post("/v1/lease", json={"id": cid}).json()
    media = c.get("/" + res["path"])
    assert (
        media.status_code == 200
        and "secret" not in media.text
        and "token" not in media.text
    )
    leaf = media.text.strip().splitlines()[-1]
    stream = c.get(leaf, headers={"Range": "bytes=1-2"})
    assert (
        stream.content == b"BC"
        and stream.status_code == 206
        and stream.headers["content-range"] == "bytes 1-2/4"
    )
    c.post("/v1/release", json={"lease": res["lease"]})
    assert c.get(leaf).status_code == 410
    with pytest.raises(transport.Rejected):
        transport.read(faults + "/redirect")
    for n in [401, 403, 404, 410, 429]:
        with pytest.raises(transport.Upstream) as exc:
            transport.read(faults + "/" + str(n))
        assert exc.value.status == n and exc.value.retry == 65


def test_coalesced():
    async def check():
        resolver = sessions.Resolver()
        calls = []

        async def refresh(url):
            calls.append(url)
            await asyncio.sleep(0.01)
            return "ready"

        resolver.run = refresh
        assert (
            await asyncio.gather(*(resolver.resolve("same") for _ in range(8)))
            == ["ready"] * 8
        )
        assert len(calls) == 1

    asyncio.run(check())


def test_dispatcharr_dvr(client):
    now = time.time()

    def api(p, path, method="GET", body=None):
        if path.startswith("/api/core/"):
            return {"version": "test"}
        if path.startswith("/api/channels/channels/"):
            return {
                "results": [
                    dict(
                        id=2,
                        name="Sports",
                        uuid="abcd",
                        epg_data_id=19,
                        tvg_id="not-guide",
                    )
                ]
            }
        if path.startswith("/api/epg/epgdata/"):
            return [dict(id=19, tvg_id="mapped")]
        if path.startswith("/api/epg/grid/"):
            return {
                "data": [
                    dict(
                        tvg_id="mapped",
                        title="NBA: A vs B",
                        start_time=catalog.iso(now + 3600),
                        end_time=catalog.iso(now + 6000),
                    )
                ]
            }
        if method == "POST":
            assert body["channel"] == 2 and catalog.stamp(
                body["start_time"]
            ) == pytest.approx(now + 3480, abs=1, rel=0)
            return dict(id=9)
        return []

    with patch("catalog.api", api), patch("hub.api", api):
        assert client.post(
            "/v1/admin/provider",
            json=dict(kind="dispatcharr", url="https://server.invalid", limit=2),
        ).is_success
        e = client.get("/v1/catalog").json()["catalog"]["events"][0]
        body = dict(event=e["id"], pre="2", post="10")
        assert client.post("/v1/record", json=body).is_success
        assert client.post("/v1/record", json=body).status_code == 409


def test_directory_import(client):
    import community

    markup = """<nav><a href="/watch">Watch</a></nav>
    <a href="/games/north-south"><b>North</b> vs South</a>
    <a href="javascript:void(0)">Watch</a>
    <a href="https://127.0.0.1/admin">watch</a>
    <script>document.write('<a href="/live">watch</a>')</script>
    <iframe src="https://video.example.org/player"></iframe>
    <video><source src="https://video.example.org/game.m3u8?token=abcxyz"/></video>
    <a href="https://video.example.org/game.m3u8?token=abcxyz">duplicate</a>"""
    rows = community.links(markup.encode(), "https://example.org/nba")
    assert len(rows) == 3 and "https://example.org/games/north-south" in rows
    result = client.post(
        "/v1/admin/provider",
        json=dict(
            kind="community",
            name="NBA",
            file=encoded(markup),
            url="https://example.org/nba",
        ),
    )
    assert result.is_success and result.json()["count"] == 3
    cat = client.get("/v1/catalog")
    assert "abcxyz" not in cat.text and not cat.json()["catalog"]["events"]
    stations = cat.json()["catalog"]["channels"]
    assert sum(c["kind"] == "directory" for c in stations) == 2
    assert all(c["url"] == "" for c in stations)
    plain = "NFL RedZone | https://media.example.org/live.m3u8\nhttps://video.example.org/game"
    assert (
        client.post(
            "/v1/admin/provider", json=dict(kind="community", file=encoded(plain))
        ).json()["count"]
        == 2
    )
    with pytest.raises(transport.Rejected):
        community.links(
            b'<title>Just a moment...</title><a href="https://example.org/watch">Watch</a>'
        )


def test_selected_directory_to_lease(client):
    import community

    index = {"https://example.org/game": ("Stars vs Waves", "example.org")}
    feed = {
        "https://media.example.org/play.m3u8?session=hidden": (
            "Stream 1",
            "media.example.org",
        )
    }
    with patch("community.index", side_effect=[index, feed]) as read:
        listing = client.post("/v1/community", json={}).json()
        assert listing["status"] == "ok"
        assert client.post("/v1/community", json={}).json() == listing
        assert read.call_count == 1 and read.call_args.args[0] == community.SPORTSURGE
        parent = listing["channels"][0]["id"]
        source = client.post("/v1/community", json={"id": parent}).json()["channels"][0]
        assert "hidden" not in str(source)
        assert (
            client.post(
                "/v1/community", json={"id": "https://example.org/admin"}
            ).status_code
            == 404
        )
        assert read.call_count == 2
    code = client.post("/v1/admin/code", json={}).json()["code"]
    other = client.post("/v1/pair", json={"code": code, "name": "TV"}).json()["token"]
    assert (
        client.post(
            "/v1/lease",
            json={"id": source["id"]},
            headers={"Authorization": "Bearer " + other},
        ).status_code
        == 404
    )
    acquired = client.post("/v1/lease", json={"id": source["id"]})
    assert (
        acquired.is_success
        and acquired.json()["path"].endswith(".m3u8")
        and "hidden" not in acquired.text
    )
    assert client.post(
        "/v1/release", json={"lease": acquired.json()["lease"]}
    ).is_success


def test_directory_blocked(client):
    with patch("community.index", side_effect=transport.Upstream(403)):
        assert client.post("/v1/community", json={}).json() == {
            "status": "blocked",
            "channels": [],
        }
