"""Pinned DNS for the hub's registered origins, including every relay hop."""

import gzip, hashlib, http.client, io, ipaddress, re, socket, time
from urllib.parse import urlsplit, urljoin

MAX = 24_000_000


class Rejected(ValueError):
    pass


class Upstream(Exception):
    def __init__(self, status, retry=0):
        self.status, self.retry = status, retry


def identity(value):
    return hashlib.sha256(str(value).encode()).hexdigest()[:24]


def origin(url):
    u = urlsplit(url)
    if (
        u.scheme not in ("https", "http")
        or not u.hostname
        or u.username is not None
        or any(ord(c) < 32 or c == "\\" for c in url)
    ):
        raise Rejected("address")
    return u.scheme, u.hostname, u.port or (443 if u.scheme == "https" else 80)


def destination(url, local=None):
    scheme, host, port = origin(url)
    answers = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    ips = [ipaddress.ip_address(x[4][0]) for x in answers]
    for ip in ips:
        if ip.version == 6 and ip.ipv4_mapped:
            ip = ip.ipv4_mapped
        if (
            ip.is_loopback
            or ip.is_link_local
            or ip.is_multicast
            or ip.is_reserved
            or ip.is_unspecified
            or str(ip) == "100.100.100.200"
        ):
            raise Rejected("blocked")
        if not ip.is_global:
            if local != (scheme, host, port) or not ip.is_private:
                raise Rejected("local")
    return str(ips[0])


def unpack(data, limit=MAX):
    if data[:2] == b"\x1f\x8b":
        with gzip.GzipFile(fileobj=io.BytesIO(data)) as file:
            data = file.read(limit + 1)
    if len(data) > limit:
        raise Rejected("limit")
    return data


def request(url, *, headers=None, local=None, method="GET", body=None, raw=False):
    headers = dict(headers or {})
    for _ in range(5):
        scheme, host, port = origin(url)
        ip = destination(url, local)
        u = urlsplit(url)
        conn = (
            http.client.HTTPSConnection
            if scheme == "https"
            else http.client.HTTPConnection
        )(host, port, timeout=12)
        conn._create_connection = lambda address, timeout, *args, **kw: (
            socket.create_connection((ip, port), timeout)
        )
        try:
            conn.request(
                method,
                (u.path or "/") + ("?" + u.query if u.query else ""),
                body=body,
                headers={
                    "Accept-Encoding": "identity",
                    "User-Agent": "SportsDeck/0.1",
                    **headers,
                },
            )
            r = conn.getresponse()
            if r.status in (301, 302, 303, 307, 308):
                link = r.getheader("Location")
                if not link:
                    raise Rejected("redirect")
                target = urljoin(url, link)
                if origin(target) != origin(url):
                    if body or scheme == "https" and origin(target)[0] != "https":
                        raise Rejected("redirect")
                    headers = {k: v for k, v in headers.items() if k.lower() == "range"}
                    local = None
                url = target
                r.close()
                conn.close()
                continue
            if not raw and not 200 <= r.status < 300:
                retry = r.getheader("Retry-After", "")
                raise Upstream(
                    r.status, min(3600, int(retry)) if retry.isdigit() else 60
                )
            return conn, r, url
        except Exception:
            conn.close()
            raise
    raise Rejected("redirect limit")


def bounded(response, limit):
    start = time.monotonic()
    out = bytearray()
    while len(out) <= limit:
        if time.monotonic() - start > 40:
            raise Rejected("timeout")
        block = response.read1(min(65536, limit - len(out) + 1))
        if not block:
            break
        out.extend(block)
    return unpack(bytes(out), limit)


def read(url, limit=MAX, **kwargs):
    conn, r, _ = request(url, **kwargs)
    try:
        return bounded(r, limit)
    finally:
        r.close()
        conn.close()


def rewrite(data, base, register):
    text = data.decode("utf-8-sig")
    if not text.strip().startswith("#EXTM3U") or not any(
        x in text for x in ("#EXTINF:", "#EXT-X-STREAM-INF:", "#EXT-X-PART:")
    ):
        raise Rejected("manifest")

    def route(value):
        url = urljoin(base, value)
        origin(url)
        return register(url)

    out = []
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("#"):
            if "URI=" in line:
                line = re.sub(
                    r'URI="([^"]+)"', lambda m: 'URI="' + route(m[1]) + '"', line
                )
                if "URI=" in re.sub(r'URI="/media/[^"]+"', "", line):
                    raise Rejected("uri")
            if re.search("https?://", line, re.I):
                raise Rejected("external")
        elif line:
            line = route(line)
        out.append(line)
    return ("\n".join(out) + "\n").encode()
