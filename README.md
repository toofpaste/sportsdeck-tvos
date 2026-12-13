# SportsDeck

A native Apple TV sports viewer with automatic public source discovery, a guide, two- and four-stream layouts and patient playback recovery. The optional local companion handles phone-based imports, recordings and server connections.

[Download a prerelease](https://github.com/toofpaste/sportsdeck-tvos/releases) · [Install and pair](SETUP.md) · [Windows guide](docs/WINDOWS_SETUP.md) · [Integration status](docs/INTEGRATIONS.md)

**NBA and NFL** now appear from independent schedules. On Home, choose **Where to watch** for unmatched games. The official NBA Watch action opens on your phone by QR when available. **Sports → NFL → NFL RedZone** finds dedicated channels and live guide listings, including an option to add RedZone to multiview. Open **Add feed** for an authorized direct link. The app supplies no premium subscriptions.

**Community links** checks Sportsurge and imported directory listings through the paired companion. A browser challenge may prevent an automatic listing. [Setup and link imports](SETUP.md) explains the fallback. Community links always require your selection.

**The IPA requires external re-signing.** It targets tvOS 18.0 and uses AVPlayer. Opening the app retrieves the public sports catalog and available U.S. listings. Select a current game or channel to play. Choose Add game while watching, then select the next event to build a grid. Select any tile to change its audio, lock a feed or report the wrong game. A subscription may still be needed for a particular event.

One short interruption keeps the current feed. Ordinary recovery starts after a continuous corroborated 12 seconds, extended for longer HLS segments, or after at least three incidents totaling 12 seconds in two minutes. [See the full policy](docs/RECOVERY_BEHAVIOR.md).

## Development

Run swift test from the repository root. From services/hub run uv sync --frozen --all-extras followed by uv run --frozen --all-extras python -m pytest. Generate the Xcode project with XcodeGen 2.49.1 from apps/tvos. The actual CI commands, selected runner image and platform checks are in [Build and release](docs/BUILD_AND_RELEASE.md).

Read [Architecture](docs/ARCHITECTURE.md), [Event matching](docs/SOURCES_AND_EVENT_MATCHING.md), [Upstream decisions](docs/UPSTREAMS.md), [Tests](docs/TEST_RESULTS.md) and [Physical TV acceptance](docs/APPLE_TV_ACCEPTANCE.md). Keep provider inputs private. Use the [diagnostics guide](docs/PRIVACY_AND_DIAGNOSTICS.md) before sharing any report.
