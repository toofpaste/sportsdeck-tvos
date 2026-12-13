"""Serve one synthetic video to the tvOS simulator over loopback only."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys

playlist = b"""#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:4
#EXT-X-MEDIA-SEQUENCE:0
#EXTINF:4.0,
demo.ts
#EXT-X-ENDLIST
"""
# Four seconds of the ffmpeg testsrc pattern, H.264 baseline with a quiet AAC test tone.
video = Path("fixtures/webkit.mpegts").read_bytes()


class Demo(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/demo.m3u8":
            data, kind = playlist, "application/vnd.apple.mpegurl"
        elif self.path == "/demo.ts":
            data, kind = video, "video/mp2t"
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        if self.command == "GET":
            self.wfile.write(data)

    do_HEAD = do_GET


with ThreadingHTTPServer(("127.0.0.1", 0), Demo) as server:
    Path(sys.argv[1]).write_text(f"#define DECK_DEMO_PORT {server.server_port}\n")
    server.serve_forever()
