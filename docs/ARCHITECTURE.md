# Runtime architecture

The XcodeGen project compiles the native views and the same Sources/Deck files tested by Swift Package Manager. System zlib supplies bounded gzip expansion. There is no bundled playback framework. The main-actor Deck owns navigation state, catalog merge, per-account capacity, audio focus, source health and session lifetime. Each Tile owns AVPlayer and one Recovery state machine. The AVPlayerLayer bridge renders the same player through layout changes. The system handles adaptive bitrate. A second tile does not independently choose its audio.

Direct sources and automatic public channels live on Apple TV. A public catalog fetch runs independently from its slower guide pass. New data is keyed by feed and schedule identity. The deck stages refreshed data and keeps prior rows on subscription failure. XMLTV dates and recording times are epoch seconds. User-visible dates use local time.

Optional enhanced mode uses FastAPI version 1, an encrypted SQLite snapshot with schema version 1, and a ten-second status/pulse channel. The companion normalizes rows, resolves playback and supplies opaque scoped relay URLs. TV-side rules own final selection. Device revocation removes active leases. Suspended TV code cannot schedule unattended operations. Use Dispatcharr for those. The hub has no background monitoring authority over unrelated clients.

The companion enforces DNS destination checks for each registered request and redirect, origin-scoped headers, bounded XML expansion, HLS URI rewriting and streaming byte ranges. Its optional metadata worker uses a restricted request adapter and a fixed subprocess argument vector. Direct playback uses Apple networking and should use trusted subscriptions. See the privacy guide for transport limits.
