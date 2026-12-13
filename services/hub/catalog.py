import community
import re, json, time, datetime as dt, base64, functools
from urllib.parse import urljoin, urlsplit, urlencode, quote
from defusedxml import ElementTree as ET
from transport import read, unpack, identity, origin, Rejected, Upstream


def stamp(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def iso(t):
    return dt.datetime.fromtimestamp(t, dt.timezone.utc).isoformat()


def xmltime(t):
    return dt.datetime.strptime(
        t if len(t) > 14 else t + " +0000", "%Y%m%d%H%M%S %z"
    ).timestamp()


def event(channel, title, category, start, end, detail="", **kwargs):
    title = title.strip()
    league, sep, text = title.partition(": ")
    if not sep:
        league, text = category, title
    game, _, stage = text.partition(" • ")
    participants = re.split(r" (?:vs\.?|at|@|v) ", game, flags=re.I)
    desc = (title + " " + category + " " + detail).lower()
    labels = {
        "highlights": "highlight",
        "replay": "replay",
        "alternate": "alternate",
        "featured": "featured",
        "whiparound": "whip",
        "commentary": "commentary",
    }
    coverage = next((k for k, v in labels.items() if v in desc), "full")
    if coverage == "full" and re.search(r"\bred ?zone\b", desc):
        coverage = "whiparound"
    result = dict(
        id=identity((channel, start, title, detail)),
        title=text,
        league=league,
        start=start,
        end=end,
        channel=channel,
        coverage=coverage,
        participants=participants if len(participants) == 2 else [],
        stage=(detail + " " + stage).strip(),
        division="",
        external="",
        status="",
        sport="",
        updated=time.time(),
    )
    result.update(kwargs)
    return result


def playlist(data, base):
    attrs = {}
    name = ""
    for row in unpack(data).decode("utf-8-sig").splitlines():
        line = row.strip()
        if line.startswith("#EXTINF:"):
            attrs = dict(re.findall(r'([\w-]+)="([^"]*)"', line))
            name = line.rsplit(",", 1)[-1].strip()
        elif line.startswith("#EXTGRP:"):
            attrs["group-title"] = line[8:]
        elif line and line[0] != "#":
            url = urljoin(base, line)
            try:
                origin(url)
            except Rejected:
                continue
            yield name or attrs.get("tvg-name", "Channel"), url, attrs
            attrs = {}
            name = ""


def xmltv(data, channels):
    by = {}
    for c in channels:
        if c["guide"]:
            by.setdefault(c["guide"], []).append(c)
    now = time.time()
    for row in ET.fromstring(unpack(data), forbid_dtd=True).iter("programme"):
        try:
            start, end = xmltime(row.get("start")), xmltime(row.get("stop"))
        except (ValueError, TypeError):
            continue
        if end <= start or end < now - 86400 or start > now + 604800:
            continue
        for c in by.get(row.get("channel"), []):
            e = event(
                c["id"],
                row.findtext("title", ""),
                row.findtext("category", c["group"]),
                start,
                end,
                " ".join(
                    filter(
                        None, [row.findtext("sub-title"), row.findtext("episode-num")]
                    )
                ),
            )
            if c["kind"] == "tunarr":
                e["coverage"] = "personal"
            if row.find("previously-shown") is not None:
                e["coverage"] = "replay"
            yield e


@functools.lru_cache(maxsize=6)
def public(file, hour):
    return json.loads(
        read("https://iptv-org.github.io/api/" + file + ".json", limit=48_000_000)
    )


def local_origin(p):
    return (
        origin(p["url"])
        if p.get("local")
        and p["kind"] in ("jellyfin", "dispatcharr", "tunarr", "m3u", "direct")
        else None
    )


def auth(p):
    if p["kind"] == "dispatcharr":
        return {"X-API-Key": p["secret"]}
    if p["kind"] == "jellyfin":
        return {"X-Emby-Token": p["secret"]}
    return {}


def api(p, path, method="GET", body=None):
    data = read(
        p["url"].rstrip("/") + path,
        local=local_origin(p),
        headers={**auth(p), "Content-Type": "application/json"},
        method=method,
        body=json.dumps(body).encode() if body is not None else None,
    )
    return json.loads(data) if data else {}


def listing(value):
    if isinstance(value, list):
        return value
    return value.get("results", value.get("data", value.get("Items", [])))


def load(p):
    kind = p["kind"]
    base = p.get("url", "").rstrip("/")
    local = local_origin(p)
    rows = {}
    events = []
    guide = p.get("guide")
    records = []
    caps = []

    def add(name, url, guide="", group="", variant="", subtype=None, **attrs):
        if url:
            origin(url)
        u = urlsplit(url)
        code = identity((p["id"], str(variant) or (name, guide, u.hostname, u.path)))
        rows[code] = dict(
            id=code,
            account=p["id"],
            name=name or "Untitled",
            group=group or p["name"],
            guide=str(guide or ""),
            url="",
            kind=subtype or kind,
            limit=p["limit"],
            domain=identity(u.hostname or base),
            country="",
            language="",
            catchup="",
            logo="",
            _url=url,
            **attrs,
        )
        return rows[code]

    if kind in ("m3u", "tunarr"):
        if kind == "tunarr":
            base += "/api/channels.m3u"
            guide = p["url"].rstrip("/") + "/api/xmltv.xml"
        data = (
            unpack(base64.b64decode(p["file"]))
            if p.get("file")
            else read(base, local=local)
        )
        if b"#EXT-X-TARGETDURATION:" in data or b"#EXT-X-STREAM-INF:" in data:
            if not base:
                raise Rejected("hosted HLS required")
            add(p["name"], base)
        else:
            for name, url, a in playlist(data, base):
                c = add(
                    name,
                    url,
                    a.get("tvg-id", a.get("tvg-name", name)),
                    a.get("group-title", ""),
                )
                c.update(
                    country=a.get("tvg-country", ""),
                    language=a.get("tvg-language", ""),
                    logo=a.get("tvg-logo", ""),
                    catchup=a.get("catchup-source", ""),
                )
                if len(rows) > 20000:
                    raise Rejected("large")
    elif kind == "community":
        if p.get("file"):
            found = community.links(
                base64.b64decode(p["file"], validate=True),
                p.get("url", ""),
                pasted=True,
            )
        else:
            found = community.index(p["url"])
        rows = community.channels(found, p, p["name"])
        caps.append("Unverified community listings")
        guide = ""
    elif kind in ("web", "direct"):
        add(p["name"], p["url"], p["name"], "Web video" if kind == "web" else "Direct")
    elif kind == "xtream":
        query = urlencode(dict(username=p["user"], password=p["secret"]))
        channels = json.loads(
            read(base + "/player_api.php?" + query + "&action=get_live_streams")
        )
        for ch in channels:
            stream = str(int(ch["stream_id"]))
            add(
                ch["name"],
                base
                + "/live/"
                + quote(p["user"], safe="")
                + "/"
                + quote(p["secret"], safe="")
                + "/"
                + stream
                + ".m3u8",
                ch.get("epg_channel_id"),
                variant=stream,
            )
        guide = guide or base + "/xmltv.php?" + query
    elif kind == "public":
        hour = int(time.time() / 3600)
        langs = {(f["channel"], f["id"]): f["languages"] for f in public("feeds", hour)}
        lookup = {
            c["id"]: c
            for c in public("channels", hour)
            if (p.get("category") or "sports") in c["categories"]
            and (not p.get("country") or c["country"] == p["country"].upper())
        }
        for s in public("streams", hour):
            meta = lookup.get(s.get("channel"))
            languages = langs.get((s["channel"], s["feed"]), [])
            if not meta or p.get("language") and p["language"] not in languages:
                continue
            if not s["url"].startswith(("https://", "http://")):
                continue
            c = add(
                s["title"],
                s["url"],
                s["channel"],
                _headers={
                    k: v
                    for k, v in [
                        ("Referer", s.get("referrer")),
                        ("User-Agent", s.get("user_agent")),
                    ]
                    if v
                },
            )
            c.update(country=meta["country"], language=",".join(languages))
    elif kind == "dispatcharr":
        ver = api(p, "/api/core/version/")
        caps.append("Dispatcharr " + str(ver.get("version", "detected")))
        channels = listing(api(p, "/api/channels/channels/?page_size=1000"))
        index = {}
        mappings = {
            row["id"]: row["tvg_id"]
            for row in listing(api(p, "/api/epg/epgdata/?page_size=1000"))
        }
        for item in channels:
            if not item.get("uuid"):
                continue
            guide_id = (
                mappings.get(
                    item.get("effective_epg_data_id") or item.get("epg_data_id")
                )
                or item.get("effective_tvg_id")
                or item.get("tvg_id")
            )
            c = add(
                item["name"],
                base + "/proxy/ts/stream/" + item["uuid"] + "?output_format=hls",
                guide_id,
                variant=item["id"],
                _channel=item["id"],
            )
            if guide_id:
                index.setdefault(guide_id, []).append(c)
        for program in listing(api(p, "/api/epg/grid/")):
            for ch in index.get(program.get("tvg_id"), []):
                if not program.get("title"):
                    continue
                events.append(
                    event(
                        ch["id"],
                        program["title"],
                        program.get("category") or "Sports",
                        stamp(program["start_time"]),
                        stamp(program["end_time"]),
                        program.get("sub_title") or "",
                    )
                )
        try:
            recordings = listing(api(p, "/api/channels/recordings/"))
            caps.append("DVR")
            for r in recordings:
                prop = r.get("custom_properties") or {}
                state = prop.get("status", "scheduled")
                records.append(
                    dict(
                        id=str(r["id"]),
                        state=state,
                        start=stamp(r["start_time"]),
                        end=stamp(r["end_time"]),
                    )
                )
                if state in ("completed", "stopped", "interrupted"):
                    add(
                        prop.get("title") or "Recording " + str(r["id"]),
                        base + "/api/channels/recordings/" + str(r["id"]) + "/file/",
                        group="Recording • " + state,
                        subtype="recording",
                    )
        except Upstream:
            pass
    elif kind == "jellyfin":
        ver = api(p, "/System/Info/Public")
        caps.append("Jellyfin " + ver["Version"])
        index = {}
        for path, subtype in [
            ("/LiveTv/Channels", "jellyfin"),
            ("/LiveTv/Recordings", "recording"),
            (
                "/Items?Recursive=true&IncludeItemTypes=Video,Movie&Genres=Sports&Limit=250",
                "recording",
            ),
        ]:
            try:
                items = listing(api(p, path))
            except Upstream:
                continue
            caps.append(path.split("?")[0])
            for item in items:
                index[item["Id"]] = add(
                    item["Name"],
                    "",
                    variant=item["Id"],
                    subtype=subtype,
                    _item=item["Id"],
                )
        try:
            for prog in listing(api(p, "/LiveTv/Programs?Limit=1000")):
                c = index.get(prog.get("ChannelId"))
                if c:
                    events.append(
                        event(
                            c["id"],
                            prog["Name"],
                            "Sports",
                            stamp(prog["StartDate"]),
                            stamp(prog["EndDate"]),
                        )
                    )
        except Upstream:
            pass
    elif kind == "addon":
        root = base.removesuffix("/manifest.json")
        manifest = json.loads(read(root + "/manifest.json", limit=512000))
        resources = [
            r.get("name") if isinstance(r, dict) else r for r in manifest["resources"]
        ]
        if "stream" not in resources:
            raise Rejected("No HTTP streams")
        for cat in manifest.get("catalogs", [])[:12]:
            if not re.search(
                "sport|replay|live", cat.get("name", "") + " " + cat["id"], re.I
            ):
                continue
            typ = quote(cat["type"], safe="")
            ident = quote(cat["id"], safe="")
            for meta in json.loads(
                read(root + "/catalog/" + typ + "/" + ident + ".json")
            ).get("metas", [])[:100]:
                mid = quote(meta["id"], safe="")
                add(
                    meta["name"],
                    "",
                    group="Unverified sports catalog",
                    variant=(typ, mid),
                    _stream=root + "/stream/" + typ + "/" + mid + ".json",
                    _meta=root + "/meta/" + typ + "/" + mid + ".json",
                )
    elif kind == "schedule":
        dates = dt.datetime.now(dt.timezone.utc).date()
        for offset in (0, 1):
            day = (dates + dt.timedelta(days=offset)).isoformat()
            path = (
                "https://www.thesportsdb.com/api/v1/json/"
                + quote(p["secret"], safe="")
                + "/eventsday.php?"
                + urlencode({"d": day, "l": p["category"]})
            )
            for match in json.loads(read(path)).get("events") or []:
                if not match.get("strTimestamp"):
                    continue
                t = stamp(match["strTimestamp"])
                teams = [s for s in (match["strHomeTeam"], match["strAwayTeam"]) if s]
                events.append(
                    event(
                        "",
                        match["strEvent"],
                        match["strLeague"],
                        t,
                        t + 3 * 3600,
                        participants=teams,
                        external="tsdb:" + match["idEvent"],
                        sport=match["strSport"],
                        status=match.get("strStatus") or "",
                    )
                )
    else:
        raise Rejected("type")
    for row in rows.values():
        row["guide"] = p.get("crosswalk", {}).get(row["id"], row["guide"])
    if kind != "community" and (guide or p.get("xml")):
        xml = base64.b64decode(p["xml"]) if p.get("xml") else read(guide, local=local)
        for e in xmltv(xml, rows.values()):
            if len(events) > 50000:
                raise Rejected("size")
            events.append(e)
    if not rows and kind != "schedule":
        raise Rejected("No channels")
    return dict(
        rows=rows, events=events, records=records, caps=caps, updated=time.time()
    )
