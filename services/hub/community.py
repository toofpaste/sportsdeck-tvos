"""Read public directory links as data. Neither scripts nor user cookies are imported."""

import asyncio
import ipaddress
import re
import time
from collections import OrderedDict
from html.parser import HTMLParser
from urllib.parse import urljoin, urlsplit, urldefrag

from transport import Rejected, Upstream, bounded, identity, origin, request

SPORTSURGE = "https://sportsurge.net/"
MAX_PAGE = 2_000_000
MEDIA = (".m3u8", ".mp4", ".m4v")
IGNORE = re.compile(
    r"\b(?:advertisement|casino|signup|login|privacy|bonus|telegram|discord|betting|download|register|subscribe|sign in)\b",
    re.I,
)
EVENT = re.compile(
    r"\b(?:vs|versus|at|v|red ?zone|nba|nfl|nhl|mlb|soccer|basketball|football|tennis|hockey|boxing|ufc|fight|live|stream\w*|game|watch|player|link|feed|source|channel|server|match)\b| @ ",
    re.I,
)


def target(value, base=""):
    if not value or len(value) > 3072 or value.startswith(("#", "?")):
        raise Rejected("not a page")
    link = urldefrag(urljoin(base, value.strip())).url
    scheme, host, port = origin(link)
    if (
        scheme != "https"
        or port != 443
        or "." not in host
        or host.endswith((".internal", ".local", ".localhost"))
        or not re.fullmatch(r"[a-z0-9.-]+", host)
        or link == base
    ):
        raise Rejected("public HTTPS required")
    try:
        addr = ipaddress.ip_address(host)
    except ValueError:
        pass
    else:
        if not addr.is_global:
            raise Rejected("private")
    return link


def is_media(url):
    return urlsplit(url).path.lower().endswith(MEDIA)


class Directory(HTMLParser):
    def __init__(self, base):
        super().__init__()
        self.base = base
        self.anchor = None
        self.skip = None
        self.rows = {}

    def add(self, label, value, explicit=False):
        if len(self.rows) >= 160:
            return
        try:
            url = target(value, self.base)
        except (ValueError, TypeError):
            return
        u = urlsplit(url)
        label = " ".join(label.split())[:100]
        if (
            IGNORE.search(label)
            or u.path.lower().endswith(
                (
                    ".apk",
                    ".exe",
                    ".js",
                    ".css",
                    ".zip",
                    ".pdf",
                    ".png",
                    ".jpg",
                    ".svg",
                    ".m3u",
                )
            )
            or (
                not explicit
                and not is_media(url)
                and not EVENT.search(
                    label + " " + u.path.replace("-", " ").replace("_", " ")
                )
            )
        ):
            return
        # URLs and query parameters stay private even when the original link text is a URL.
        if "://" in label or "?" in label or not label:
            label = "Feed" if is_media(url) else "Video page"
        self.rows.setdefault(url, (label, u.hostname))

    def handle_starttag(self, tag, attrs):
        if self.skip:
            return
        if tag in ("script", "style", "template", "noscript", "nav", "footer"):
            self.skip = tag
            return
        a = dict(attrs)
        title = a.get("aria-label") or a.get("title") or ""
        if tag == "a" and a.get("href"):
            self.anchor = [a["href"], title]
        if tag in ("video", "source", "iframe") and a.get("src"):
            self.add(title, a["src"], True)

    def handle_endtag(self, tag):
        if self.skip:
            if tag == self.skip:
                self.skip = None
        elif tag == "a" and self.anchor:
            self.add(self.anchor[1], self.anchor[0])
            self.anchor = None

    def handle_data(self, text):
        if not self.skip and self.anchor and len(self.anchor[1]) < 180:
            self.anchor[1] += " " + text[:180]


def links(data, base="", pasted=False):
    if len(data) > MAX_PAGE:
        raise Rejected("large page")
    text = data.decode("utf-8-sig", errors="replace")
    if any(
        mark in text.lower()
        for mark in (
            "challenges.cloudflare.com",
            "just a moment...</title>",
            "captcha-container",
        )
    ):
        raise Rejected("interactive page")
    parser = Directory(base)
    if pasted and "<" not in text:
        for line in text.splitlines()[:300]:
            label, _, address = line.rpartition("|")
            parser.add(label.strip(), address.strip(), True)
    else:
        parser.feed(text)
        parser.close()
    return parser.rows


def index(url):
    conn, response, final = request(target(url))
    try:
        return links(bounded(response, MAX_PAGE), final)
    finally:
        response.close()
        conn.close()


def channels(rows, provider, title=""):
    result = {}
    for url, (label, host) in rows.items():
        code = identity((provider["id"], url))
        name = " • ".join(filter(None, (title, label, host)))
        result[code] = dict(
            id=code,
            account=provider["id"],
            name=name,
            guide="",
            group=host,
            url="",
            kind="community" if is_media(url) else "directory",
            limit=provider["limit"],
            domain=identity(host),
            language="",
            country="",
            catchup="",
            logo="",
            _url=url,
        )
    return result


class Browser:
    """Short-lived capabilities for a fixed public index or an already registered page."""

    def __init__(self):
        self.pages = OrderedDict()
        self.lock = asyncio.Lock()
        self.budget = []
        self.provider = dict(
            id="community-index", kind="community", limit=4, url=SPORTSURGE
        )

    def expire(self):
        for key, (_, until, _, _) in list(self.pages.items()):
            if until <= time.monotonic():
                self.pages.pop(key, None)

    def lookup(self, code, owner, active):
        self.expire()
        for (who, _, _), (rows, _, pid, _) in self.pages.items():
            if (
                who == owner
                and code in rows
                and (pid == self.provider["id"] or pid in active)
            ):
                return rows[code]
        return None

    def clear(self):
        self.pages.clear()

    async def browse(self, parent, owner, providers):
        if parent and parent["kind"] != "directory":
            raise Rejected("not a directory")
        provider = providers.get(parent["account"]) if parent else self.provider
        if parent and parent["account"] == self.provider["id"]:
            provider = self.provider
        if not provider or provider["kind"] != "community":
            raise Rejected("unregistered")
        url = parent["_url"] if parent else SPORTSURGE
        key = (owner, provider["id"], url)
        async with self.lock:
            self.expire()
            if key not in self.pages:
                now = time.monotonic()
                self.budget = [t for t in self.budget if t > now - 60]
                if len(self.budget) >= 12:
                    raise Rejected("busy")
                self.budget.append(now)
                status = "ok"
                try:
                    rows = channels(await asyncio.to_thread(index, url), provider)
                    if not rows:
                        status = "empty"
                except Upstream as e:
                    status = "blocked" if e.status in (401, 403) else "unavailable"
                    rows = {}
                except Exception:
                    status, rows = "unavailable", {}
                if len(self.pages) >= 40:
                    self.pages.popitem(last=False)
                self.pages[key] = (rows, time.monotonic() + 300, provider["id"], status)
            rows, _, _, status = self.pages[key]
            return dict(
                status=status,
                channels=[
                    {k: v for k, v in row.items() if not k.startswith("_")}
                    for row in rows.values()
                ],
            )
