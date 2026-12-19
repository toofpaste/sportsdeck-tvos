# SportsDeck for iPhone

## StreamEast Premium

Open **Settings → StreamEast Premium → Sign in with Google**. Tap **Open StreamEast**. Choose **Continue with Google** in your browser, enter the six characters shown in SportsDeck under **QR Sign In**, and switch back to SportsDeck. You can also open the activation page on another device. Use the Google account with an active membership. If a code expires, request a new one. Approve only your own device at [StreamEast activation](https://auth.streamea.st/activate).

After approval the app returns to **Home**. Select **Watch Premium** or tap a live game. When there’s one exact match, SportsDeck opens the first available Premium feed. Tap **Feeds** to change it. If there’s no exact match, choose the game manually. The **Public servers** button uses EmbedSE separately.

When a Premium game starts, SportsDeck tries to open the iPhone fullscreen player. Tap the video for iOS playback controls. Close the fullscreen player to return to SportsDeck and switch feeds. **Fullscreen** reopens the iPhone player. **Fill** crops the top and bottom of a 16:9 picture in the in-app player to remove side bars. **Fit** restores the full picture and scoreboard.

If the game still asks for sign-in, tap **Use Premium playlist** or go to **Settings → StreamEast Premium → Premium playlist**. Open [My Account → IPTV](https://auth.streamea.st/my-account/?tab=iptv) and copy your personal **M3U + HLS** link. Paste the complete HTTPS link in SportsDeck and tap **Connect playlist**. Keep the link private. No companion is needed.

A working link is saved in this iPhone’s Keychain. The app returns to Home. When you choose a game, SportsDeck opens the saved playlist first, with matching team feeds listed at the top when available. Select a channel to play. **Use website** switches back to the browser. **Remove playlist** forgets only the link. **Sign out** clears both website data and the saved Premium link on this device. Each device needs its own setup.

## Picture in Picture

Turn on **Settings → General → Picture in Picture → Start PiP Automatically** on your iPhone. Play a game fullscreen, then swipe Home or switch apps. Tap the floating video to see the controls and return to SportsDeck. Force-quitting the app ends playback.

Use a single native feed or expand one game from multiview. The other tiles pause while you're away. With the Premium website, swipe Home from the iPhone fullscreen player or use the PiP icon in its playback controls. If the SportsDeck PiP button opens fullscreen, the website did not confirm direct PiP. Swipe Home from there. Some feeds restrict these features. Your Premium playlist is another way to use iOS playback.

## Install

1. Open [Releases](https://github.com/toofpaste/sportsdeck-tvos/releases) and choose **SportsDeck for iPhone**. Download the file ending in **-ios-unsigned.ipa** and SHA256SUMS. Compare the file hash with Get-FileHash in PowerShell or shasum -a 256 on a Mac.
2. Sign the IPA with your iOS signing tool using an iPhone-compatible signing identity and profile. Install it on an iPhone running iOS 18 or later. Signing for tvOS cannot install it on iPhone. This release contains no provisioning profile or signing key.
3. Turn the phone sideways in either direction. Public channel discovery and NBA, MLB, NHL and NFL schedules start automatically. For an offline trial, turn off automatic discovery in **Settings** and enable **Synthetic demo**. Live streams can use substantial mobile data, especially in multiview.

## StreamEast and team feeds

Open **Watch StreamEast** on Home or in a game’s details. SportsDeck checks the public EmbedSE schedule used by Tab Lockdown about once per minute while active. It matches both teams, league and start time. NFL RedZone is a separate event under **Sports → NFL** when available.

The player starts with automatic selection. Tap **Servers** for team feeds and individual servers. A server marked online may still be unavailable in your browser or location. If playback fails, try **Open in browser**, switch servers or return to game details for native feeds. Only native feeds support multiview. **Recently checked HLS feeds** lists public channels with readable live media playlists on this network. Decoding is not guaranteed.

The empty [player page](https://toofpaste.github.io/sportsdeck-tvos/) runs on GitHub Pages. Links carry a match ID and optional server number in the URL fragment. Playing contacts GitHub Pages, EmbedSE and the player’s services. The player may show ads. Switch off automatic discovery in Settings to stop schedule and directory requests. Live listings and server names were verified. Test browsers encountered third-party storage restrictions and a provider HTTP 401, so real EmbedSE playback remains unconfirmed.

## Touch controls

- **Home** shows the featured game, live listings and channels. Tap a live card to watch a matched feed. Touch and hold a card for more actions. Pull down to refresh. If no playable feed matches a game, open **Where to watch** for provider suggestions, league links or community listings. League sites may display scores.
- **Sports → NFL → NFL RedZone** lists RedZone feeds and an option to add your own. A Home shortcut appears around Sunday games or when guide coverage is live. A compatible feed or provider is required.
- **Guide** shows the next two hours. Tap a channel to tune in or a program for details, reminders and available recording actions. Press and hold a channel to favorite it. **Search** finds teams, events and channels.
- In the player, **Add game** returns to browsing with the current feeds playing. Select another feed to fill the grid. Tap a tile for audio, use its speaker to mute, and open the ellipsis for expansion, captions, audio tracks, source selection, recovery and closing that tile. Tap the eye icon to hide controls and tap the video to bring them back.
- **Browse** keeps playback running in the app. The player icon next to the tabs takes you back. **Stop Playback** ends the sessions. Save a layout and open **Library → Restore multiview** while those games are still on. Reminders appear while the app is open.
- **Settings → Direct sources** accepts a stream, M3U with optional XMLTV, or Xtream credentials. The player uses AVPlayer, typically with HLS or MP4. Use only sources you have permission to watch. Listings and guides cannot guarantee access.

## Optional companion

The same Windows companion serves both devices. Keep your current installation if you already use the companion from Apple TV build 6. For a new PC, extract the hub ZIP and follow the [Windows guide](https://github.com/toofpaste/sportsdeck-tvos/blob/ios/docs/WINDOWS_SETUP.md). Keep it running on a trusted private network. Avoid exposing HTTP to the internet.

Open the companion address in Safari on the same Wi-Fi, use the console code to sign in, then create a fresh **TV code** in **Devices**. Enter that code and the companion address including the port in **Settings → Windows companion**. Allow Local Network access. The companion lists this device as iPhone. The Apple TV keeps its own pairing. Favorites and sources managed by the same companion can sync across devices. If reinstalling or changing signing identities, back up the companion first and be ready to pair again or re-enter local sources.

The companion handles managed provider streams, DVR and community directory imports. Community pages can show ads or spoilers, require a browser check, or have no compatible stream. The iPhone uses public WebKit APIs and an ephemeral browser session for video pages. Only compatible direct HTTPS video can be handed to AVPlayer. The optional web resolver runs on the companion.

## Build and verification

The [iOS branch](https://github.com/toofpaste/sportsdeck-tvos/tree/ios/apps/ios) contains an independent XcodeGen project and a [dedicated workflow](https://github.com/toofpaste/sportsdeck-tvos/blob/ios/.github/workflows/iphone.yml). Pushes to ios run the device build, Swift and companion tests and iPhone simulator checks. Successful builds publish a uniquely tagged iPhone prerelease with checksums, a manifest and screenshots. To rebuild an existing commit, open its Actions run and choose **Re-run all jobs**. Pull request jobs have read-only access.

The iPhone project compiles the model, source adapters, AVPlayer coordinator, matching and recovery code from the matching Apple TV build. The phone has its own interface, bundle ID, icon and installation. No changes to the Apple TV project or its release workflow are required.

Simulator tests use offline fixtures. Physical-device checks still needed after signing include launch in both landscape directions, audio routing and interruption recovery, live network changes, sustained four-stream decoding and heat, companion pairing, provider access and recordings. The [shared integrations report](https://github.com/toofpaste/sportsdeck-tvos/blob/ios/docs/INTEGRATIONS.md) covers provider limits. Its Apple TV hardware and browser notes apply to tvOS only.
