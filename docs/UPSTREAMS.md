# Source inventory

See [upstreams.lock.json](../upstreams.lock.json) for repository URLs, inspection revisions, release references and dependency paths. The Python environment and distribution hashes are in services/hub/uv.lock. The app uses original Swift code and Apple system libraries. All optional servers and the guide grabber run separately.

AerioTV fd2a9105a5707e86df88f10b5c3aed932d8e69e8 declares AGPL-3.0-or-later with additional permissions. Its own notices identify plain MPVKit 1.0.0, FFmpeg, mpv and SwiftDraw. Its unchanged Aerio_tvOS target failed [on Xcode 26.6](https://github.com/toofpaste/sportsdeck-tvos/actions/runs/49040874599) in ChannelListView, the remuxer, Home, Movies and Multiview. The fallback uses SwiftUI, AVPlayer, XcodeGen and system zlib. No upstream application sources, binaries, icons or entitlement profiles were copied.

Dispatcharr and Jellyfin use versioned server APIs. Swiftfin and the Jellyfin Swift SDK are MPL-2.0 references. Tunarr uses the pinned service's /api/channels.m3u and /api/xmltv.xml. The iptv-org data projects are Unlicense. The epg project runs from its own checked-out source when requested. The public directory and guide are fetched at runtime and are not redistributed with the IPA.

Yattee links yattee/yattee-server. Its server and the client informed a standalone host resolver using locked yt-dlp. NuvioTVOS, the Stremio SDK, Telly and Kodi IPTV Simple were reviewed as format or design references. No Swiftfin, Nuvio, Telly, Kodi or Yattee code is embedded. Orbrisa includes third-party notices but no clear project-wide reuse grant. Private WebKit cannot be verified on physical hardware here. pyatv runs only on the companion.
