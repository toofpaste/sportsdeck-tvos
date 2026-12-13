from urllib.parse import quote
import asyncio, sys, json, time, secrets, re, os
from pathlib import Path
from collections import deque
from urllib.parse import urljoin, urlsplit, urlencode, parse_qs
from fastapi import HTTPException
from fastapi.responses import StreamingResponse, Response
from transport import (
    identity,
    request,
    read,
    origin,
    Rejected,
    Upstream,
    rewrite,
    bounded,
)
from catalog import api, local_origin, auth


class Resolver:
    def __init__(self):
        self.jobs = {}
        self.cache = {}
        self.hits = deque()
        self.lock = asyncio.Semaphore(2)

    async def resolve(self, url):
        if self.cache.get(url, {}).get("expires", 0) > time.time() + 30:
            return self.cache[url]
        if url not in self.jobs:
            task = asyncio.create_task(self.run(url))
            self.jobs[url] = task
            task.add_done_callback(lambda _: self.jobs.pop(url, None))
        return await asyncio.shield(self.jobs[url])

    async def run(self, url):
        now = time.time()
        while self.hits and self.hits[0] < now - 60:
            self.hits.popleft()
        if len(self.hits) >= 6:
            raise HTTPException(429, "Resolver busy")
        self.hits.append(now)
        async with self.lock:
            proc = await asyncio.create_subprocess_exec(
                sys.executable,
                "-s",
                str(Path(__file__).with_name("resolve.py")),
                stdin=-1,
                stdout=-1,
                stderr=-3,
                limit=65536,
                env={
                    k: v
                    for k, v in os.environ.items()
                    if k.upper()
                    in ("PATH", "SYSTEMROOT", "TEMP", "TMP", "WINDIR", "PATHEXT")
                },
            )
            try:
                async with asyncio.timeout(30):
                    proc.stdin.write((url + "\n").encode())
                    await proc.stdin.drain()
                    proc.stdin.close()
                    line = await proc.stdout.readline()
                    if await proc.wait() != 0 or not line:
                        raise Rejected("Web resolution failed")
                    result = json.loads(line)
                    origin(result["url"])
                    expiry = parse_qs(urlsplit(result["url"]).query).get(
                        "expire", [now + 300]
                    )[0]
                    result["expires"] = min(float(expiry), now + 300)
                    self.cache[url] = result
                    return result
            finally:
                if proc.returncode is None:
                    proc.kill()
                    await proc.wait()


resolver = Resolver()


def jelly(p, c, session):
    item = c["_item"]
    profile = {
        "Name": "SportsDeck",
        "MaxStreamingBitrate": 14000000,
        "TranscodingProfiles": [
            dict(
                Type="Video",
                Container="ts",
                Protocol="hls",
                VideoCodec="h264",
                AudioCodec="aac",
                Context="Streaming",
            )
        ],
        "DirectPlayProfiles": [
            dict(
                Type="Video",
                Container="mp4,m4v",
                VideoCodec="h264,hevc",
                AudioCodec="aac",
            )
        ],
    }
    info = api(
        p,
        "/Items/" + item + "/PlaybackInfo",
        "POST",
        dict(
            AutoOpenLiveStream=True,
            IsPlayback=True,
            DeviceProfile=profile,
            MaxStreamingBitrate=14000000,
        ),
    )
    media = info["MediaSources"][0]
    live = media.get("LiveStreamId")
    report = dict(
        ItemId=item,
        PlaySessionId=info.get("PlaySessionId"),
        MediaSourceId=media["Id"],
        LiveStreamId=live,
    )
    session["jelly"] = report
    path = media.get("TranscodingUrl") or media.get("DirectStreamUrl")
    if not path and media.get("SupportsDirectPlay"):
        path = (
            "/Videos/"
            + item
            + "/stream?"
            + urlencode(dict(Static="true", MediaSourceId=media["Id"]))
        )
    if not path:
        raise Rejected("No playback route")
    api(p, "/Sessions/Playing", "POST", report)
    return urljoin(p["url"].rstrip("/") + "/", path.lstrip("/"))


def cleanup(session):
    p = session["p"]
    if "jelly" in session:
        report = session["jelly"]
        try:
            api(p, "/Sessions/Playing/Stopped", "POST", report)
        finally:
            if report.get("LiveStreamId"):
                api(
                    p,
                    "/LiveStreams/Close?"
                    + urlencode({"liveStreamId": report["LiveStreamId"]}),
                    "POST",
                )
    if session.get("dispatch"):
        api(p, "/api/proxy/hls/sessions/" + session["dispatch"] + "/", "DELETE")


class Pool:
    def __init__(self):
        self.leases = {}
        self.cool = {}
        self.media = asyncio.Semaphore(20)

    def used(self, pid):
        return sum(s["p"]["id"] == pid for s in self.leases.values())

    async def drop(self, key, owner=None):
        s = self.leases.get(key)
        if s and (owner == s["owner"] or owner == None):
            self.leases.pop(key)
            try:
                await asyncio.to_thread(cleanup, s)
            except Exception:
                pass

    async def sweep(self):
        for key, s in list(self.leases.items()):
            if s["until"] < time.monotonic():
                await self.drop(key)

    async def lease(self, p, c, owner, recording=0):
        await self.sweep()
        if (
            self.used(p["id"]) + recording >= p["limit"]
            or self.cool.get(p["id"], 0) > time.monotonic()
        ):
            raise HTTPException(429, "Provider busy")
        key = secrets.token_urlsafe(24)
        session = self.leases[key] = dict(
            owner=owner,
            p=p,
            source=c["id"],
            targets={},
            until=time.monotonic() + 50,
            state="resolving",
            reason="",
        )
        try:
            url = c["_url"]
            headers = auth(p) | c.get("_headers", {})
            if p["kind"] == "jellyfin":
                url = await asyncio.to_thread(jelly, p, c, session)
            elif p["kind"] == "web" or c.get("kind") == "directory":
                answer = await resolver.resolve(url)
                url = answer["url"]
                headers = answer["headers"]
            elif p["kind"] == "addon":
                try:
                    meta = json.loads(
                        await asyncio.to_thread(read, c["_meta"], limit=512000)
                    )["meta"]
                except (Upstream, KeyError):
                    meta = None
                if (
                    meta
                    and meta.get("id")
                    and not c["_meta"].endswith(
                        "/" + quote(meta["id"], safe="") + ".json"
                    )
                ):
                    raise Rejected("Mismatched add-on metadata")
                streams = json.loads(
                    await asyncio.to_thread(read, c["_stream"], limit=512000)
                )["streams"]
                url = next(
                    (
                        x["url"]
                        for x in streams
                        if x.get("url", "").startswith(("https://", "http://"))
                        and not x.get("behaviorHints", {}).get("proxyHeaders")
                    ),
                    None,
                )
                if not url:
                    raise Rejected("No HTTP feed")
            session.update(
                scope=origin(url) if not auth(p) else origin(p["url"]), headers=headers
            )
            return dict(lease=key, path=self.register(key, url, 0).lstrip("/"))
        except BaseException:
            await self.drop(key)
            raise

    def register(self, key, url, depth):
        if depth > 6:
            raise Rejected("nesting")
        links = self.leases[key]["targets"]
        suffix = Path(urlsplit(url).path).suffix.lower()
        if suffix not in (".m3u8", ".mp4", ".ts", ".m4s", ".aac", ".vtt", ".m4v"):
            suffix = ".bin"
        handle = identity((url, depth)) + suffix
        if len(links) >= 2048 and handle not in links:
            for k in list(links)[1:513]:
                links.pop(k)
        links[handle] = (url, depth)
        return "/media/" + key + "/" + handle

    async def stream(self, key, handle, range_value):
        s = self.leases.get(key)
        if not s or s["until"] < time.monotonic() or handle not in s["targets"]:
            raise HTTPException(410)
        url, depth = s["targets"][handle]
        p = s["p"]
        headers = s["headers"].copy() if origin(url) == s["scope"] else {}
        if range_value and not handle.endswith(".m3u8"):
            if not re.fullmatch(r"bytes=\d*-\d*", range_value):
                raise HTTPException(416)
            headers["Range"] = range_value
        await self.media.acquire()
        try:
            conn, r, final = await asyncio.to_thread(
                request, url, local=local_origin(p), headers=headers
            )
        except BaseException as e:
            self.media.release()
            if isinstance(e, Upstream) and e.status == 429:
                self.cool[p["id"]] = time.monotonic() + e.retry
            raise

        def done():
            r.close()
            conn.close()
            self.media.release()

        kind = r.getheader("Content-Type", "application/octet-stream").split(";")[0]
        if "html" in kind.lower():
            done()
            raise Rejected("HTML")
        if "mpegurl" in kind.lower() or urlsplit(final).path.endswith(".m3u8"):
            try:
                if p["kind"] == "dispatcharr" and origin(final) == s["scope"]:
                    m = re.search(r"/proxy/hls/([\w-]+)/", final)
                    if m:
                        s["dispatch"] = m[1]
                data = await asyncio.to_thread(bounded, r, 512000)
                result = rewrite(
                    data, final, lambda u: self.register(key, u, depth + 1)
                )
                return Response(
                    result,
                    media_type="application/vnd.apple.mpegurl",
                    headers={"Cache-Control": "no-store"},
                )
            finally:
                done()

        async def blocks():
            try:
                while key in self.leases:
                    block = await asyncio.to_thread(r.read1, 65536)
                    if not block:
                        return
                    yield block
            finally:
                done()

        response_headers = {
            name: r.getheader(name)
            for name in ["Content-Range", "Content-Length", "Accept-Ranges"]
            if r.getheader(name)
        }
        return StreamingResponse(
            blocks(), status_code=r.status, media_type=kind, headers=response_headers
        )
