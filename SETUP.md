# Start watching on Apple TV

1. In [Releases](https://github.com/toofpaste/sportsdeck-tvos/releases), choose the newest published SportsDeck build. Development builds are prereleases. Download the file ending in **-tvos-unsigned.ipa** and SHA256SUMS. Compare the hash using Get-FileHash in PowerShell or shasum -a 256 on a Mac.
2. Give that IPA to your existing Apple TV signer, using a tvOS profile for your device. Install on tvOS 18 or later. The original unsigned file cannot launch by itself.
3. Open SportsDeck. It automatically fetches the iptv-org public sports catalog, prioritizes your region and loads available U.S. XMLTV data. Channels appear before the guide finishes. Turn automatic discovery off in Settings if desired. Access, coverage and availability depend on the broadcaster.
4. Move across the cards. Select a current event to watch it, or go up to **Details & feeds** for source selection, recording and reminders. Use **Add game** in playback, then select another channel or event. Select a tile for sound, captions and recovery controls. Back returns to browsing. **Stop Playback** releases the sessions.
5. For additional sources use **Settings → Direct sources** or install the companion. Try Settings → Synthetic demo for four offline test patterns.

## StreamEast Premium

Open **Settings → StreamEast Premium → Sign in with Google**. Scan the QR code with your phone or open the activation page in a browser. Choose **Continue with Google** and enter the six characters on your TV under **QR Sign In**. Use the Google account with an active membership. If a code expires, request a new one. Approve only your own device at [StreamEast activation](https://auth.streamea.st/activate).

Choose **StreamEast Premium** on a game or NFL RedZone. Pick a feed from the website’s Premium list. When the game cannot be matched uniquely, choose from the live games. The regular **Watch StreamEast** button still uses the public EmbedSE player. Premium web playback is single-view. The site controls playback and access.

The TV keeps the device page open during approval. Once your account is connected, it can use the public live schedule when the interactive page fails. Only StreamEast can confirm access to a Premium feed. The app tries the website’s own Sign In link once if a game opens as a guest.

If the schedule still fails after trying up to two alternate websites, press **Select** on **Try again** to keep your session. Press **Right** for **New sign-in code** or **Up** to switch websites. If a game or player fails, **Back** returns to the list. The globe switches between the supplied mirrors and their v2 hosts. **Sign out** clears this app’s StreamEast website data on this device. Each app needs its own approval. Manage other devices on the [StreamEast account page](https://auth.streamea.st/my-account/). If the web player cannot play a feed, the provider also supports adding a personal **M3U + HLS** link in Direct sources. Keep that link private.

## StreamEast game players

Automatic discovery checks the public EmbedSE schedule used by Tab Lockdown about once a minute while the app is active. Home puts live games with servers first. Open **Watch StreamEast** from the featured game or a game’s details. The player tries automatic server selection. Select **Servers** for available team feeds, language choices and individual servers. Online counts come from the provider. They do not establish successful playback. The player may show ads.

The Apple TV player starts in **Mobile** mode to request the iPhone layout. This changes only the embedded player’s user agent. If the player reports that the browser cannot play the stream, SportsDeck tries **Apple TV** mode once with the same game and server selection. Choose **Player** to see which video formats WebKit reports and switch modes manually. **Retry** keeps the team feed and starts again in Mobile mode. No automatic mode change occurs after playback starts.

In Apple TV mode, compatible players that use Hls.js can play a direct HTTPS playlist through WebKit’s built-in HLS decoder when Media Source playback is unsupported. This requires a player that exposes the standard Hls.js interface. Streams that require custom loading, a license or other browser features may still fail.

Press the center of the Siri Remote to show the controls. Use **Mute** or **Unmute** to change sound and **Fullscreen** to hide the controls and expand the picture. Press the center, an arrow or Back to bring the controls back. Press Back again to leave. Play/Pause works in either view.

SportsDeck requests sound after playback begins. If the website requires a separate press, select **Unmute**. Your mute choice carries over when switching servers in the same game. The next game starts with sound requested again. Fullscreen keeps the original aspect ratio, so some broadcasts can have black bars.

If the feed still fails, choose **Servers** or **Watch matched TV feed** when an eligible native source exists. The **Open on phone** QR button displays a QR code for that game in Safari. You can also open the game in SportsDeck for iPhone. From your iPhone try AirPlay or Control Center → Screen Mirroring and select this Apple TV. The provider, network and device determine whether sharing is available.

A webpage cannot be added to the native multiview grid. **Recently checked HLS feeds** means the device read a live media playlist on the current network. Decoding and geographic availability can still vary.

The [public player page](https://toofpaste.github.io/sportsdeck-tvos/) is a static, empty player shell. Only a match ID and optional server number go in the URL fragment. Opening a game contacts GitHub Pages, EmbedSE and the player's services. Use only broadcasts you have permission to access. Disable **Find public sports automatically** to stop automatic directory and schedule checks.

## NBA, MLB, NHL, NFL and RedZone

Leave **Find public sports automatically** on. The TV checks NBA, MLB, NHL and NFL schedules even if your playlists are empty. In **Live Now** or **Sports**, select **Where to watch** for broadcasters, potential local channels and the official league page. Look for **Watch on NBA.com** to scan a game-specific Watch link. Access may require an account. External pages may reveal scores.

Open **Sports → NFL → NFL RedZone** any day or use the Home shortcut around the Sunday afternoon slate. SportsDeck looks for a RedZone station or an on-air RedZone program. Choose **Watch RedZone** or **Add to multiview**. A channel without guide data is marked unconfirmed. If missing, connect your provider or choose **Add feed** and enter an authorized HTTPS media link. Use the NFL app for NFL+ Premium. A subscription page cannot be used as an HLS link.

## Community directories

Use **Community links** in a game’s details, in NFL RedZone, or in Settings. With the new Hub paired, opening this screen checks Sportsurge.net and any saved directory listings. Both teams must appear in a label for it to be suggested on a matchup. **Browse all links** shows other entries. Choose **Inspect page** to look for feeds, or **Try feed** for a direct stream. An external video page needs the optional web resolver. Use only services you have permission to access.

Sportsurge returned a browser verification page during testing. If that happens, scan the QR code on TV, then use **Add source → Community directory** on the companion. Enter a public directory address, upload a saved HTML listing, or paste one HTTPS link per line. A label is optional. For example, enter `North Stars vs City Waves | https://example.org/watch`. Use the original page address with saved HTML to resolve relative links. A copied list is a snapshot. URL subscriptions refresh about every five minutes. The TV browser is experimental and availability varies.

## Pair the optional Windows companion

Extract the entire SportsDeck-Hub ZIP on a trusted Windows x64 PC. Verify its SHA-256 first. If Windows marked the downloaded archive as blocked, use Properties → Unblock on the verified ZIP before extracting. In PowerShell, from the extracted folder, run the following with **your PC's private LAN IPv4 address** in place of the example.

    .\scripts\windows\Start.ps1 -Address 192.168.1.20

Start.cmd without arguments binds only to the PC. First launch downloads pinned uv, Python and dependencies. Open the printed address on your phone on the same private Wi-Fi. Enter the console's short-lived code. In **Devices** create a TV code and enter it with the hub address in SportsDeck Settings. Allow Local Network access on the TV. Use **Sources** to add accounts or files and **Guide & DVR** for crosswalks and preferences. New imports sync while the app is open. Leave this PC running for hub sources.

The default LAN transport is HTTP. Keep it on a private, trusted network with no port forwarding. Use a device-trusted HTTPS reverse proxy on other networks. [Windows setup](https://github.com/toofpaste/sportsdeck-tvos/blob/main/docs/WINDOWS_SETUP.md) covers optional tools and backups.
