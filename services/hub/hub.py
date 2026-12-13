import asyncio, os, sqlite3, json, secrets, contextlib, shutil, time, io, re, hashlib
from collections import deque
from pathlib import Path
from contextlib import asynccontextmanager
from fastapi import FastAPI, Request, HTTPException
from fastapi.responses import JSONResponse, Response, FileResponse
from fastapi.staticfiles import StaticFiles
from cryptography.fernet import Fernet
import qrcode, qrcode.image.svg
from catalog import load, api, iso
import community
from sessions import Pool
from transport import Rejected, Upstream, origin
from remote import Remote

HERE = Path(__file__).parent
VERSION = "0.1.0"


def hash_token(s):
    return hashlib.sha256(s.encode()).hexdigest()


class Store:
    def __init__(self, path):
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
        if os.name != "nt":
            os.chmod(path, 0o700)
        self.path = path
        key = path / "hub.key"
        if not key.exists():
            with key.open("xb") as f:
                f.write(Fernet.generate_key())
        if os.name != "nt":
            os.chmod(key, 0o600)
        self.cipher = Fernet(key.read_bytes())
        self.db = sqlite3.connect(path / "hub.sqlite", check_same_thread=False)
        self.db.execute(
            "CREATE TABLE IF NOT EXISTS settings (id integer PRIMARY KEY, content BLOB NOT NULL)"
        )
        self.db.execute("PRAGMA user_version = 1")
        row = self.db.execute("SELECT content FROM settings WHERE id=1").fetchone()
        self.state = (
            json.loads(self.cipher.decrypt(row[0]))
            if row
            else dict(
                providers={},
                clients={},
                prefs={"favorites": [], "order": [], "aliases": {}, "reserve": True},
                revision=0,
                history=[],
            )
        )

    def save(self, bump=False):
        if bump:
            self.state["revision"] += 1
        payload = self.cipher.encrypt(
            json.dumps(self.state, separators=(",", ":")).encode()
        )
        with self.db:
            self.db.execute("INSERT OR REPLACE INTO settings VALUES (1,?)", (payload,))


def safe_name(s):
    return str(s)[:60] if re.fullmatch(r"[\w .()'-]{1,60}", str(s)) else "Source"


def application(path, initial=None):
    store = Store(path)
    state = store.state
    providers = state["providers"]
    pool = Pool()
    explorer = community.Browser()
    remote = Remote()
    codes = {}
    attempts = deque()
    pending = {}
    refreshing = set()
    locks = {}
    log = deque(state["history"], maxlen=80)

    def code(role):
        value = "%08d" % secrets.randbelow(100000000)
        codes[value] = (role, time.time() + 300)
        return value

    first = code("admin")
    if initial is not None:
        initial.append(first)
    else:
        print("One-use admin code (5 minutes)", first, flush=True)

    def active():
        return [p for p in providers.values() if p["enabled"]]

    def allrows():
        return {k: v for p in active() for k, v in p["catalog"]["rows"].items()}

    def record_count(p, begin=None, end=None):
        return sum(
            r["state"] in ("recording", "scheduled", "pending")
            and r["start"] < (end or time.time() + 60)
            and r["end"] > (begin or time.time())
            for r in p["catalog"]["records"]
        )

    def history(text):
        log.appendleft([int(time.time()), text])
        state["history"] = list(log)

    async def refresh(p):
        if p["id"] in refreshing:
            raise HTTPException(409, "Import already running")
        if p.get("next", 0) > time.time():
            raise HTTPException(429, "Wait before refreshing")
        refreshing.add(p["id"])
        try:
            result = await asyncio.to_thread(load, p)
            p["catalog"] = result
            p["error"] = ""
            p["next"] = time.time() + (120 if p["kind"] == "schedule" else 5)
        except Exception as e:
            p["error"] = (
                f"HTTP {e.status}"
                if isinstance(e, Upstream)
                else "Check address, format and access"
            )
            p["next"] = time.time() + (e.retry if isinstance(e, Upstream) else 30)
            raise HTTPException(422, p["error"]) from None
        finally:
            refreshing.discard(p["id"])

    async def background():
        while True:
            await asyncio.sleep(12)
            await pool.sweep()
            for p in active():
                if p["kind"] in ("web", "direct") or (
                    p["kind"] == "community" and p.get("file")
                ):
                    continue
                if (
                    time.time() - p["catalog"]["updated"]
                    > ({"dispatcharr": 60, "community": 300}.get(p["kind"], 1800))
                    and p.get("next", 0) < time.time()
                ):
                    with contextlib.suppress(HTTPException):
                        await refresh(p)
                    store.save(True)

    @asynccontextmanager
    async def lifespan(app):
        task = asyncio.create_task(background())
        try:
            yield
        finally:
            task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await task
            for key in list(pool.leases):
                await pool.drop(key)
            store.save()
            store.db.close()

    app = FastAPI(
        title="SportsDeck Hub",
        version=VERSION,
        lifespan=lifespan,
        docs_url=None,
        redoc_url=None,
    )
    app.state.pool = pool
    app.state.store = store

    @app.middleware("http")
    async def protect(req: Request, call):
        route = req.url.path
        if req.headers.get("origin") and req.headers["origin"] != str(
            req.base_url
        ).rstrip("/"):
            return JSONResponse({"detail": "Origin rejected"}, 403)
        if req.method == "POST":
            if (
                not req.headers.get("content-length", "").isdigit()
                or int(req.headers["content-length"]) > 24000000
            ):
                return JSONResponse({"detail": "Upload too large"}, 413)
            if "application/json" not in req.headers.get("content-type", ""):
                return JSONResponse({}, 415)
        if route.startswith("/v1/") and route not in ["/v1/pair", "/v1/health"]:
            key = hash_token(
                req.headers.get("authorization", "").removeprefix("Bearer ")
            )
            client = state["clients"].get(key)
            if not client:
                return JSONResponse({"detail": "Pair again"}, 401)
            if route.startswith("/v1/admin/") and client["role"] != "admin":
                return JSONResponse({}, 403)
            req.state.owner = key
        try:
            res = await call(req)
        except Upstream as e:
            return JSONResponse(
                {"detail": "Upstream unavailable"},
                e.status if 400 <= e.status < 600 else 502,
            )
        except Exception:
            return JSONResponse(
                {"detail": "Check source type, access and connectivity"}, 422
            )
        res.headers["X-Content-Type-Options"] = "nosniff"
        res.headers["Content-Security-Policy"] = (
            "default-src 'self'; img-src 'self' data: blob:; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
        )
        res.headers["Referrer-Policy"] = "no-referrer"
        return res

    @app.exception_handler(Exception)
    async def failed(req, err):
        return JSONResponse({"detail": "Request failed"}, 400)

    @app.get("/v1/health")
    async def health():
        return dict(version=VERSION, apiMin=1, apiMax=1)

    @app.post("/v1/pair")
    async def pair(body: dict[str, str]):
        now = time.time()
        while attempts and attempts[0] < now - 60:
            attempts.popleft()
        if len(attempts) >= 10:
            raise HTTPException(429, "Try later")
        role, expires = codes.pop(body.get("code", ""), ("", 0))
        if expires <= now:
            attempts.append(now)
            raise HTTPException(401, "Invalid or expired code")
        token = secrets.token_urlsafe(32)
        ident = hash_token(token)
        state["clients"][ident] = dict(
            name=safe_name(body.get("name", "Device")), role=role, id=ident[:16]
        )
        store.save()
        return dict(token=token, role=role)

    @app.post("/v1/admin/code")
    async def newcode(body: dict):
        return {"code": code("admin" if body.get("admin") else "tv")}

    @app.post("/v1/admin/revoke")
    async def revoke(body: dict):
        for k, v in list(state["clients"].items()):
            if v["id"] == body["id"]:
                state["clients"].pop(k)
                for l, s in list(pool.leases.items()):
                    if s["owner"] == k:
                        await pool.drop(l)
        store.save()
        return {"ok": "yes"}

    @app.get("/v1/admin/qr")
    async def qr(request: Request):
        stream = io.BytesIO()
        qrcode.make(
            str(request.base_url), image_factory=qrcode.image.svg.SvgPathImage
        ).save(stream)
        return Response(stream.getvalue(), media_type="image/svg+xml")

    @app.get("/v1/status")
    async def status(request: Request):
        return dict(
            revision=str(state["revision"]), send=pending.get(request.state.owner, "")
        )

    @app.get("/v1/catalog")
    async def catalog(request: Request):
        prefs = state["prefs"]
        public = [
            {
                k: v
                for k, v in c.items()
                if not k.startswith("_") and k not in ["logo", "catchup"]
            }
            | {"logo": "", "catchup": ""}
            for c in allrows().values()
        ]
        events = [e for p in active() for e in p["catalog"]["events"]]
        return dict(
            revision=state["revision"],
            catalog=dict(aliases=prefs["aliases"], channels=public, events=events),
            favorites=prefs["favorites"],
            order=prefs["order"],
            send=pending.pop(request.state.owner, ""),
        )

    @app.get("/v1/admin/dashboard")
    async def dashboard():
        return dict(
            version=VERSION,
            clients=list(state["clients"].values()),
            prefs=state["prefs"],
            history=list(log),
            free=shutil.disk_usage(store.path).free,
            sessions=[
                dict(state=s["state"], reason=s["reason"]) for s in pool.leases.values()
            ],
            providers=[
                {k: p[k] for k in ("id", "name", "kind", "limit", "enabled", "error")}
                | dict(
                    count=len(p["catalog"]["rows"]),
                    caps=p["catalog"]["caps"],
                    updated=p["catalog"]["updated"],
                    records=p["catalog"]["records"],
                    used=pool.used(p["id"]),
                )
                for p in providers.values()
            ],
        )

    @app.post("/v1/admin/provider")
    async def provider(body: dict):
        uid = body.get("id") or secrets.token_hex(10)
        p = {
            k: body.get(k, "")
            for k in (
                "url",
                "secret",
                "user",
                "guide",
                "kind",
                "category",
                "country",
                "language",
                "file",
                "xml",
            )
        }
        p.update(
            name=safe_name(body.get("name") or p["kind"]),
            id=uid,
            limit=max(1, min(12, int(body.get("limit", 1)))),
            enabled=True,
            local=body.get("local") is True,
            crosswalk={},
        )
        if uid == explorer.provider["id"]:
            raise Rejected("reserved")
        if p["kind"] == "community":
            p["local"] = False
            if p.get("file") and len(p["file"]) > 2_666_672:
                raise Rejected("file size")
            if not p.get("file") and not p["url"]:
                p["url"] = community.SPORTSURGE
            if p["url"]:
                community.target(p["url"])
        if p["url"]:
            origin(p["url"])
        if not p["url"] and not p["file"] and p["kind"] not in ("public", "schedule"):
            raise Rejected()
        await refresh(p)
        if not body.get("test"):
            explorer.clear()
            providers[uid] = p
            store.save(True)
        return dict(
            id=uid, count=len(p["catalog"]["rows"]), events=len(p["catalog"]["events"])
        )

    @app.post("/v1/admin/change")
    async def change(body: dict):
        p = providers[body["id"]]
        op = body["action"]
        explorer.clear()
        if op == "delete" or op == "toggle":
            p["enabled"] = not p["enabled"]
            if op == "delete":
                providers.pop(body["id"])
            if op == "delete" or not p["enabled"]:
                for key, s in list(pool.leases.items()):
                    if s["p"]["id"] == p["id"]:
                        await pool.drop(key)
        elif op == "refresh":
            await refresh(p)
        elif op == "map":
            p["crosswalk"][body["channel"]] = body["guide"]
            p["next"] = 0
            await refresh(p)
        else:
            raise Rejected()
        store.save(True)
        return {"ok": "yes"}

    @app.post("/v1/admin/preferences")
    async def preferences(body: dict):
        state["prefs"] = dict(
            favorites=[safe_name(x) for x in body["favorites"][:80]],
            order=list(dict.fromkeys(str(v)[:60] for v in body["order"][:32])),
            aliases={str(k).lower(): str(v) for k, v in body["aliases"].items()},
            reserve=bool(body["reserve"]),
        )
        store.save(True)
        return {"ok": "yes"}

    @app.post("/v1/admin/send")
    async def send(body: dict):
        if body["id"] not in allrows():
            raise Rejected()
        for k, d in state["clients"].items():
            if d["role"] == "tv":
                pending[k] = body["id"]
        return {"ok": "yes"}

    @app.post("/v1/admin/remote")
    async def command(body: dict):
        try:
            result = await remote.command(
                body["action"], body["host"], body.get("pin"), state
            )
        except ImportError:
            raise HTTPException(412, "Install optional remote dependencies")
        except Exception:
            raise HTTPException(
                409, "Check pairing, app and remote feature availability"
            )
        store.save()
        return dict(result=result)

    def channel_for(code, owner):
        row = allrows().get(code) or explorer.lookup(
            code, owner, {p["id"] for p in active()}
        )
        if not row:
            raise HTTPException(404, "Source expired or disabled")
        return row

    @app.post("/v1/community")
    async def browse(request: Request, body: dict[str, str]):
        owner = request.state.owner
        parent = channel_for(body["id"], owner) if body.get("id") else None
        return await explorer.browse(parent, owner, {p["id"]: p for p in active()})

    @app.post("/v1/lease")
    async def acquire(request: Request, body: dict[str, str]):
        c = channel_for(body["id"], request.state.owner)
        p = (
            explorer.provider
            if c["account"] == explorer.provider["id"]
            else providers[c["account"]]
        )
        async with locks.setdefault(p["id"], asyncio.Lock()):
            return await pool.lease(
                p,
                c,
                request.state.owner,
                0 if p is explorer.provider else record_count(p),
            )

    @app.get("/media/{key}/{handle}")
    async def media(key: str, handle: str, request: Request):
        return await pool.stream(key, handle, request.headers.get("range"))

    @app.post("/v1/release")
    async def release(request: Request, body: dict[str, str]):
        await pool.drop(body["lease"], request.state.owner)
        return {"ok": "yes"}

    @app.post("/v1/pulse")
    async def pulse(request: Request, body: dict[str, str]):
        s = pool.leases.get(body["lease"])
        if not s or s["owner"] != request.state.owner:
            raise HTTPException(410)
        s["until"] = time.monotonic() + 50
        reason = (
            body["reason"]
            if body["reason"]
            in [
                "Authorization",
                "Capacity",
                "Playback error",
                "Sustained buffering",
                "Repeated buffering",
                "Startup timeout",
                "Refresh playlist",
            ]
            else ""
        )
        if reason and reason != s["reason"]:
            history(reason)
        s.update(state=safe_name(body["state"]), reason=reason)
        return {"ok": "yes"}

    @app.post("/v1/diagnostics")
    async def diagnostics(body: dict[str, str]):
        for line in body["events"].splitlines()[:36]:
            if re.fullmatch(
                r"(Source [\da-f]{5} • cooldown|Resyncing live • (Authorization|Capacity|Playback error|Sustained buffering|Repeated buffering|Startup timeout))",
                line,
            ):
                history(line)
        store.save()
        return {"ok": "yes"}

    @app.post("/v1/record")
    async def record(body: dict[str, str]):
        p, event = next(
            (p, e)
            for p in active()
            for e in p["catalog"]["events"]
            if e["id"] == body["event"] and "DVR" in p["catalog"]["caps"]
        )
        start = max(
            time.time(), event["start"] - max(0, min(60, int(body["pre"]))) * 60
        )
        end = event["end"] + max(0, min(120, int(body["post"]))) * 60
        async with locks.setdefault(p["id"], asyncio.Lock()):
            required = max(int(state["prefs"]["reserve"]), pool.used(p["id"]))
            if end <= start or record_count(p, start, end) + required >= p["limit"]:
                raise HTTPException(409, "No recording capacity")
            data = dict(
                channel=p["catalog"]["rows"][event["channel"]]["_channel"],
                start_time=iso(start),
                end_time=iso(end),
            )
            result = await asyncio.to_thread(
                api, p, "/api/channels/recordings/", "POST", data
            )
            p["catalog"]["records"].append(
                dict(id=str(result["id"]), state="scheduled", start=start, end=end)
            )
            store.save(True)
            return {"ok": "yes"}

    @app.post("/v1/admin/cancel")
    async def cancel(body: dict):
        p = providers[body["id"]]
        rid = str(int(body["record"]))
        row = next(r for r in p["catalog"]["records"] if str(r["id"]) == rid)
        path = "/api/channels/recordings/" + rid + "/"
        if row["state"] == "recording":
            await asyncio.to_thread(api, p, path + "stop/", "POST")
        elif row["state"] == "scheduled" and row["start"] > time.time():
            await asyncio.to_thread(api, p, path, "DELETE")
        else:
            raise HTTPException(409, "Cannot cancel in this state")
        row["state"] = "cancelled"
        store.save(True)
        return {"ok": "yes"}

    @app.get("/")
    async def home():
        return FileResponse(HERE / "static/index.html")

    app.mount("/static", StaticFiles(directory=HERE / "static"))
    return app


if __name__ == "__main__":
    import argparse, uvicorn

    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument(
        "--data",
        type=Path,
        default=Path(os.environ.get("LOCALAPPDATA", Path.home())) / "SportsDeck",
    )
    args = parser.parse_args()
    print(f"Open http://{args.host}:{args.port}", flush=True)
    uvicorn.run(
        application(args.data),
        host=args.host,
        port=args.port,
        access_log=False,
        proxy_headers=False,
        limit_concurrency=60,
        log_level="warning",
    )
