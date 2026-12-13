# Building SportsDeck

XcodeGen 2.49.1 generates SportsDeck.xcodeproj from apps/tvos/project.yml. The authoritative configuration is the checked-in spec. CI selects /Applications/Xcode_26.6.app on macos-26, tvOS SDK 26.5, deployment target 18.0 and an installed Apple TV simulator. AVPlayer uses the Apple runtime directly. No third-party XCFramework slices are required.

On a matching Mac start from a clean checkout and run these commands at repository root.

    source scripts/ci/toolchain.env
    swift test
    GITHUB_RUN_NUMBER=1 scripts/ci/build-tvos.sh

Use a new checkout or a separate build directory for each package. Staging is fresh. An existing out directory causes a failure. The device build sets signing off, includes the real arm64 executable in Payload/SportsDeck.app and preserves permissions. The validator checks ZIP integrity, metadata, CFBundleVersion, AppleTVOS-only device family, Mach-O platform and minimum version, system-library linkage, rpath, media and notices. Inspect independently using python3 scripts/ci/validate-ipa.py followed by the IPA path. It rejects thin arm64 simulator images. Re-sign only after validation.

Pull requests validate with read permissions. Main pushes and manual main builds create unique prereleases without moving latest. A version tag must match the packaged version, resolve to the built SHA and conform to SemVer. Use a prerelease suffix to keep a version preview. Update the project and packaging version together before tagging a new version. The optional baseline investigation is isolated from release jobs. No private keys or account credentials are required for builds.

Release consumes exact-run device, bundle and simulator artifacts after portable, simulator, Linux and Windows gates. The only writer is the final release job. It stages a draft, verifies target SHA, inspects metadata and re-downloads every asset before publication. SHA256SUMS includes the manifest, which only hashes the other assets. A mismatched draft, tag or existing published asset fails closed. Never overwrite an existing release. Rebuilding main creates a new identity. The workflow page and manifest record exact run and attempt numbers.
