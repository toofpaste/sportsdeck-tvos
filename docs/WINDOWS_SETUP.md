# Windows companion

Use Windows x64 with PowerShell and a private network. See SETUP.md for the initial pairing flow. Internet access is needed for first install. Start.cmd starts a local-only instance. Running Start.ps1 with -Address selects one interface. Permit TCP 8765 only on a trusted private network, preferably only from your phone and TV. Avoid changing global execution policy.

- Bootstrap.ps1 installs user-local uv 0.13.9, managed Python 3.12.14 and the exact locked environment. Run .\scripts\windows\Bootstrap.ps1 -Web -Remote to include pinned yt-dlp, its EJS components, Node 24.22.3 and pyatv. Node 22 or later is required by this yt-dlp JavaScript runtime.
- Start.ps1 uses that installation. With no browser code left, restart the hub to issue a new one. Pair another phone under Devices using a Phone code. Each code expires after five minutes and is accepted once. The QR opens the companion address. A code is still required.
- Stop with Ctrl+C in the foreground, or Stop.ps1 for the tracked hub process. Update.ps1 retrieves a new verified archive to a separate folder, or fast-forwards a Git checkout. Stop the old version first. Repeat optional flags when updating. Diagnostics.ps1 checks tool presence. FFmpeg, ffprobe and Docker are optional. No WSL is needed.
- On Linux or macOS change to services/hub, run uv sync --frozen --no-dev, then .venv/bin/python hub.py --host 192.168.1.20 with your actual private address. The API schema is at /openapi.json. The compatible API is v1. Health is /v1/health.

## Sources

The TV adds the public catalog itself. To refine it, add a Public sports source on the hub with country US, language eng and category sports, for example. Metadata refreshes hourly. For M3U use a URL or local file with absolute media URLs. Add XMLTV with matching channel IDs or correct them in Guide & DVR. Test import reads metadata without opening every stream. The direct and web forms register a link. Use Send to TV to start it. Web video pages require the Web optional install.

Enter the root URL and API key for Dispatcharr, or root URL and authorized Jellyfin token. Enable only the exact trusted LAN origin when needed. For Xtream supply a root URL, username and password. For add-ons enter an HTTPS manifest URL. For TheSportsDB enter your own key and numeric league ID. Use the remote panel to pair via the TV's Companion PIN and launch the installed app.

Optional Docker services are pinned in deploy/compose.yml. Set LAN_ADDRESS in the current shell to the host's actual private IPv4 address. Run docker compose -f deploy/compose.yml --profile tunarr up -d or substitute dispatcharr. Configure libraries and users on the service first. Use the LAN address and port 8800 for Tunarr, 9191 for Dispatcharr. Loopback is intentionally rejected by hub fetches. The default Compose bind is loopback until you choose a LAN interface.

For selected EPG generation install Git and Node 24 with npm. Copy 1–100 trusted site entries into a channels XML as described by iptv-org/epg. From the extracted folder run the following.

    services\hub\.venv\Scripts\python.exe deploy\grab.py my.channels.xml guide.xml

This separate host job checks out the locked revision and runs upstream npm installation and grab scripts. Review those scripts before use. Upload the resulting guide. Access and output depend on the site.

## Restore

Export favorites, ordering and aliases in Guide & DVR. Import on the new computer and save. For full recovery stop the hub and securely back up the entire %LOCALAPPDATA%\SportsDeck directory including the key and database together in an encrypted backup. Restore only into the same trusted account. Revoke obsolete devices. Pair the TV again after re-signing if needed. Direct-only credentials may need re-entry.

## Community directory setup

Update the Hub and IPA together. For web page resolution start the companion with the Web option. Direct HLS and compatible file links do not require yt-dlp. Open **Add source → Community directory** to register a public HTTPS page or save a one-time list of links. For a link without a descriptive title, use both team names in the display name or line label. Opening Community links on TV also tries the built-in Sportsurge address. Up to 160 results per page are read as data. A response requiring an interactive browser can leave the list empty. Importing a saved page only reads static links and never transfers the browser session. Do not upload private pages, credentials or cookies.
