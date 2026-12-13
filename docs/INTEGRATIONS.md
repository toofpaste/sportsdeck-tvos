# Integration status

| Feature | Implemented path | Evidence and limits |
|---|---|---|
| tvOS playback | SwiftUI and AVPlayer, four tiles, audio owner, source picker, recovery, library | Device-target compilation and simulator launch. No physical playback test. Requires AVPlayer-compatible media, normally HLS, MP4 or M4V. No generic raw MPEG-TS or DRM support. |
| Automatic discovery | Seven public playlists, U.S. affiliates, XMLTV and same-origin direct playlist guide discovery | 458 distinct HTTPS candidates in a Linux sample. Links can expire, fail or be geo-restricted. No continuous station scanning. |
| StreamEast / EmbedSE | Tab Lockdown API mode, per-team joins, separate RedZone, automatic or manual servers, browser and phone handoff | The owner reported successful playback on iPhone and a browser format error on Apple TV build 7. Linux WebKit received HTTP 401 from the provider. Live playback on the revised Apple TV app still needs a device test. Embedded video is single-view only. |
| Apple TV web video | Mobile WebKit profile, one format-specific retry with the standard TV profile and native HLS for compatible Hls.js players | The tvOS simulator decoded a synthetic HLS stream and reported no H.264 Media Source or Managed Media Source support. Private WebKit availability varies by OS. Streams with custom loaders, license requirements or unsupported codecs can still fail. |
| Recently checked HLS | Small, capacity-limited checks of public HLS manifests on unmetered connections | No media segment downloaded by this check. Playback still depends on codec, region and device. |
| NBA, MLB, NHL and NFL schedules | ESPN scoreboard, NBA.com card data, broadcaster and channel suggestions, official viewing QR links | Live response parsing and synthetic matching checks. Public formats may change. Links open outside SportsDeck. |
| NFL RedZone | Dedicated live program, channel or guide-ID selection, direct URL and multiview | Fixture tested. No public RedZone feed found during validation. NFL+ playback requires the official service. |
| Direct | Stream URL, M3U, XMLTV including gzip, Xtream player_api and HLS | Synthetic parser tests. Real Xtream account untested. Basic catch-up metadata retained, no general timeshift URL synthesis. |
| Hub | Phone setup, uploads, aliases, server subscriptions, relayed Range and HLS requests, leases and revocation | Browser and fault fixtures. The hub must stay up to relay its sources. |
| Dispatcharr | Version query, channels, EPG crosswalk, HLS proxy, recording list, schedule with padding, cancel and stop, playback endpoint | Synthetic grid and conflict tests. Needs API key and HLS-capable server. Only first page for large catalogs. Server decides disk availability. Completed MKV requires a compatible playback route. |
| Jellyfin | System info, live channels, guide, recordings, sports library, PlaybackInfo, HLS transcode request and session stop | Requires authorized token and server. Live server untested. Schedule recordings through Dispatcharr. |
| Tunarr | Personal channel profile, M3U and XMLTV | Pinned endpoints reviewed. Use HLS output. Never treated as a substitute for live coverage. |
| TheSportsDB | Optional user-keyed v1 eventsday by league for today and tomorrow UTC | Free tier documents 30 requests per minute. Results may be incomplete. No live score feed, delayed scores, or authoritative end times. |
| Community directories | On-demand Sportsurge lookup by the paired hub, public HTTPS directory subscriptions, pasted links, saved HTML, nested links and manual playback | Sportsurge.net returned HTTP 403 with a browser challenge in this environment. The static parser and relay flow were tested with fixtures. No live Sportsurge host playback verified. Pages requiring JavaScript or a login may be unreadable. |
| Web and add-ons | Optional yt-dlp metadata worker, HTTP sports catalogs and single playable URLs, local relay | External sites untested. Restricted to supported public pages and compatible streams. No arbitrary add-on execution, login cookies, torrents, DRM or local files. |
| pyatv | Optional Companion protocol pairing, app list, launch and remote commands | Needs actual TV on LAN. Untested on hardware. |
| Browser | Companion send-to-TV path | Experimental original browser checks private WebKit at runtime and hands off direct HTTPS video. Physical availability unverified. No Orbrisa code used. |
| Signing | Unsigned device build for re-signing | No signing material supplied. No pre-signed mode. |

Recovery and matching limits are described in the repository. This development build has no cloud sync, background TV recorder, push reminders or visual verification of event identity. It does not guarantee access to premium broadcasts.
