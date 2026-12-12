"""yt-dlp metadata only. No plugins, configs, downloads, cookies or local files."""

import io, json, sys
from transport import request, bounded, origin
from yt_dlp import YoutubeDL
from yt_dlp.networking import Response
from yt_dlp.networking.exceptions import HTTPError


class Restricted(YoutubeDL):
    def urlopen(self, req):
        if isinstance(req, str):
            url, headers, body, method = req, {}, None, "GET"
        else:
            url, headers, body, method = (
                req.url,
                dict(req.headers),
                req.data,
                req.method,
            )
        headers = {
            k: v
            for k, v in headers.items()
            if k.lower()
            in [
                "accept",
                "accept-language",
                "user-agent",
                "origin",
                "referer",
                "content-type",
                "range",
                "x-youtube-client-name",
                "x-youtube-client-version",
            ]
        }
        if method not in ("GET", "POST", "HEAD"):
            raise ValueError()
        conn, r, url = request(url, headers=headers, method=method, body=body, raw=True)
        try:
            data = bounded(r, 5_000_000)
            res = Response(io.BytesIO(data), url, dict(r.getheaders()), r.status)
            if r.status >= 400:
                raise HTTPError(res)
            return res
        finally:
            r.close()
            conn.close()


if __name__ == "__main__":
    url = sys.stdin.readline(8192).strip()
    origin(url)
    with Restricted(
        dict(
            quiet=True,
            no_warnings=True,
            noplaylist=True,
            skip_download=True,
            cachedir=False,
            enable_file_urls=False,
            allowed_extractors=["youtube", "vimeo", "generic"],
            js_runtimes={"node": {}},
            remote_components=set(),
            retries=0,
            extractor_retries=0,
            format="best[ext=mp4][acodec!=none][vcodec!=none]/best[protocol^=m3u8]",
        )
    ) as tool:
        info = tool.extract_info(url, download=False)
        target = info["url"]
        origin(target)
        headers = {
            k: v
            for k, v in info.get("http_headers", {}).items()
            if k.lower() in ("user-agent", "referer", "origin")
        }
        print(
            json.dumps(dict(url=target, headers=headers, protocol=info.get("protocol")))
        )
