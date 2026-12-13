"""Validate a thin arm64 device build and reject simulator images, regardless of CPU."""

import hashlib, plistlib, sys, zipfile, struct, re, json, stat
from pathlib import PurePosixPath, Path


def require(test, message):
    if not test:
        raise ValueError(message)


def macho(data):
    magic, cpu, sub, kind, count, length = struct.unpack_from("<6I", data)
    require(
        (magic, cpu, kind) == (0xFEEDFACF, 0x0100000C, 2),
        "Expected a thin arm64 MH_EXECUTE",
    )
    require(0 < count < 1024 and 32 + length <= len(data), "Load commands")
    at = 32
    platform = None
    paths = []
    libraries = []
    for _ in range(count):
        cmd, size = struct.unpack_from("<II", data, at)
        require(size >= 8 and at + size <= 32 + length, "Bad command")
        if cmd == 0x32:
            platform, minimum, sdk = struct.unpack_from("<III", data, at + 8)
            require(
                platform == 3 and minimum == 18 << 16 and sdk >= minimum,
                "Expected tvOS device 18.0",
            )
        if cmd in (0x8000001C, 0xC, 0x80000018, 0x8000001F):
            offset = struct.unpack_from("<I", data, at + 8)[0]
            path = data[at + offset : at + size].split(b"\0")[0].decode()
            (paths if cmd == 0x8000001C else libraries).append(path)
        require(cmd != 0x1D, "Unexpected code signature")
        at += size
    require(at == 32 + length and platform == 3, "No device build version")
    require("@executable_path/Frameworks" in paths, "Missing app rpath")
    require(
        all(
            x.startswith(("/usr/lib/", "/System/Library/", "@rpath/libswift"))
            for x in libraries
        ),
        "Unexpected non-system dylib",
    )
    require(any("/AVFoundation" in x for x in libraries), "Missing AVFoundation")


def validate(filename, expected=None):
    root = "Payload/SportsDeck.app/"
    with zipfile.ZipFile(filename) as z:
        names = z.namelist()
        require(
            len(set(names)) == len(names) and not z.testzip(),
            "Corrupt or duplicate ZIP entries",
        )
        for item in z.infolist():
            n = item.filename
            require(
                (n == "Payload/" or n.startswith(root))
                and ".." not in PurePosixPath(n).parts
                and "\\" not in n,
                n,
            )
            require(
                not stat.S_ISLNK(item.external_attr >> 16),
                "Symlink unexpected for system-only app",
            )
            require(
                not re.search(
                    r"\.(env|mobileprovision|key|pem|db|sqlite\w*|p12|m3u8?|dylib|appex|framework)(/|$)|_CodeSignature|/PlugIns/",
                    n,
                    re.I,
                ),
                n,
            )
        info = plistlib.loads(z.read(root + "Info.plist"))
        require(
            info["CFBundleIdentifier"] == "tv.sportsdeck.viewer"
            and info["CFBundleExecutable"] == "SportsDeck",
            "Identity",
        )
        require(
            info["UIDeviceFamily"] == [3]
            and info["CFBundleSupportedPlatforms"] == ["AppleTVOS"]
            and info["DTPlatformName"] == "appletvos",
            "Apple TV only",
        )
        require(
            info["MinimumOSVersion"] == "18.0"
            and info["CFBundleShortVersionString"] == "0.1.0",
            "Version",
        )
        build = info["CFBundleVersion"]
        require(
            re.fullmatch(r"[1-9]\d{0,3}", build)
            and (expected is None or build == expected),
            "Invalid build",
        )
        binary = z.getinfo(root + "SportsDeck")
        require(binary.external_attr >> 16 & 0o111, "Permissions")
        macho(z.read(binary))
        for item in ["StreamEast.js", "Assets.car", "THIRD_PARTY_NOTICES.txt", "MatchTV.js", "NativeHLS.js"] + [
            f"demo{i}.mp4" for i in range(1, 5)
        ]:
            require(z.getinfo(root + item).file_size > 80, item)
    file = Path(filename)
    return dict(
        build=build,
        sha256=hashlib.sha256(file.read_bytes()).hexdigest(),
        bytes=file.stat().st_size,
    )


if __name__ == "__main__":
    print(json.dumps(validate(*sys.argv[1:])))
