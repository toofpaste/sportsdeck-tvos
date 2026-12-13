# SportsDeck 0.1.0

The app, hub and gated release workflow are in main. The [current Actions run](https://github.com/toofpaste/sportsdeck-tvos/actions/workflows/build-release.yml) and the release manifest contain the exact commit, run ID and attempt for each package. See [published assets](https://github.com/toofpaste/sportsdeck-tvos/releases).

Checkpoint 36fc3b9966eb, run 49043634811, passed the device build, binary validation, simulator Watch and Back test, hub tests and extracted-package Windows startup. Its publication check failed on immediate draft lookup. The revised publisher validates the draft returned by GitHub, uploads by ID, verifies the server's asset list, downloads every asset and rechecks the published tag.

The [first verified prerelease](https://github.com/toofpaste/sportsdeck-tvos/actions/runs/49044136534) passed public download and checksum validation. Visual review of its simulator capture exposed a tint issue on the Home controls. The updated interface uses explicit action colors, and the remote test checks directional focus across all three actions. The release now includes that test’s synthetic Home screenshot.

No external signer, physical Apple TV or paid source accounts are present in CI. Next acceptance step after a green release is the device checklist. Use docs/INTEGRATIONS.md and docs/TEST_RESULTS.md for exact limits.
