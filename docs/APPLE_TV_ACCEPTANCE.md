# Physical Apple TV acceptance

This checklist is pending. Record hardware model, tvOS version, signer, app hash and network type. Omit account details.

- [ ] Re-sign the verified device package. Install, cold launch, relaunch after sleep, reinstall and re-pair.
- [ ] Verify automatic discovery, U.S. guide availability and offline fallback. Confirm whether chosen regional feeds are actually viewable.
- [ ] Traverse each tab and the guide using only the Siri Remote. Start playback, return, inspect focus, caption and language controls. Check VoiceOver, Reduce Motion and spoiler mode.
- [ ] Pair a phone on a trusted LAN, import a fixture, disable and remove it. Unplug the companion during direct playback and reconnect.
- [ ] Play 2 and 4 compatible sources. Switch audio, expand and restore, close tiles, test a single-connection account and note dropped frames or thermal issues.
- [ ] During one source's playback introduce a 4-second stall. Confirm no switch. Repeat three 4-second stalls within two minutes, then a sustained fault. Verify event identity, backoff, Wrong game and unchanged healthy tiles.
- [ ] Test Dispatcharr recording with padding, server space, cancellation, partial files and playback. Confirm Jellyfin teardown, regional services, pyatv launch and remote actions.
- [ ] Check downloads and updates from Windows, including persistence of preferences and removal of revoked device access.
