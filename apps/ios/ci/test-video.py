"""Serve only the simulator's offline game page, player and synthetic HLS feed."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys

page = b"""<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<div id="se-player-root" data-se-stream-user-premium="1">
  <iframe id="iframe" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen src="/player"></iframe>
</div>"""

# Wait for actual WebKit fullscreen before returning the same video to the app.
player = b"""<!doctype html><video playsinline preload="auto" loop src="/demo.m3u8"></video>
<script>
const v = document.querySelector("video");
for (const event of ["loadedmetadata", "playing", "pause", "error", "webkitbeginfullscreen", "webkitendfullscreen"]) {
  v.addEventListener(event, () => fetch("/event/" + event));
}
const check = setInterval(() => {
  if (!v.webkitDisplayingFullscreen && v.webkitPresentationMode !== "fullscreen") return;
  clearInterval(check);
  setTimeout(() => v.webkitExitFullscreen(), 7000);
}, 250);
</script>"""

# Reuse the repository's four-second H.264/AAC test pattern. Mark the timestamp
# resets between repetitions so the simulator can run through a full transition.
segment = Path("fixtures/webkit.mpegts").read_bytes()
manifest = b"#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:0\n"
manifest += b"#EXT-X-DISCONTINUITY\n".join([b"#EXTINF:4.0,\n/demo.ts\n"] * 10)
manifest += b"#EXT-X-ENDLIST\n"
assets = {
    "/nba/stars-waves/3": ("text/html", page),
    "/player": ("text/html", player),
    "/demo.m3u8": ("application/vnd.apple.mpegurl", manifest),
    "/demo.ts": ("video/mp2t", segment),
}
for event in ("loadedmetadata", "playing", "pause", "error", "webkitbeginfullscreen", "webkitendfullscreen"):
    assets["/event/" + event] = ("text/plain", b"")


class Game(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in assets:
            self.send_error(404)
            return
        mime, data = assets[self.path]
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if self.command == "GET":
            self.wfile.write(data)

    do_HEAD = do_GET


with ThreadingHTTPServer(("127.0.0.1", 0), Game) as server:
    Path(sys.argv[1]).write_text(f"#define DECK_DEMO_PORT {server.server_port}\n")
    print("Local HLS fixture ready")
    server.serve_forever()
