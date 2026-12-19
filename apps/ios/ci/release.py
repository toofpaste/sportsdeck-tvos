"""Publish an already tested pair of run artifacts. All GH inputs are argv values."""

from pathlib import Path
import time, urllib.request, urllib.parse
import subprocess, hashlib, json, os, sys, shutil, tempfile


def check(test, why):
    if not test:
        raise RuntimeError(why)


def command(*args):
    return subprocess.check_output(list(map(str, args)), text=True).strip()


def digest(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def publish():
    env = os.environ
    sha = env["GITHUB_SHA"]
    ref = env["GITHUB_REF"]
    run = env["GITHUB_RUN_ID"]
    attempt = env["GITHUB_RUN_ATTEMPT"]
    version = env["VERSION"]
    repo = env["GITHUB_REPOSITORY"]
    url = "https://github.com/" + repo
    check(
        command("git", "rev-parse", "HEAD") == sha,
        "Checkout differs from workflow commit",
    )
    check(ref == "refs/heads/ios", "Only the iOS branch can publish")
    tag = f"ios-build-{sha[:12]}-{run}-{attempt}"
    preview = True

    def api(path, *args):
        return json.loads(command("gh", "api", "repos/" + repo + "/" + path, *args))

    def verify_tag():
        return api("commits/" + tag)["sha"] == sha

    existing_tags = command("git", "ls-remote", "--tags", "origin", "refs/tags/" + tag)
    if existing_tags:
        check(verify_tag(), "Tag targets a different commit")
    out = Path("deliverables")
    out.mkdir()
    ipa = Path("device") / f"SportsDeck-{version}-{sha[:12]}-ios-unsigned.ipa"
    hub = Path("bundle") / f"SportsDeck-Hub-{version}.zip"
    inspection = json.loads(command(sys.executable, "apps/ios/ci/validate.py", ipa))
    check(
        inspection == json.loads(Path("device/inspection.json").read_text()),
        "Device inspection differs",
    )
    check(
        digest(hub) == Path("bundle/hub.sha256").read_text().strip(),
        "Hub checksum mismatch",
    )
    for item in (ipa, hub, Path("THIRD_PARTY_NOTICES.txt"), Path("apps/ios/IPHONE_SETUP.md")):
        shutil.copy(item, out / item.name)
    # xcresulttool exports UUID filenames. Only ship the named, synthetic UI fixture.
    screens = Path("screens")
    tests = json.loads((screens / "manifest.json").read_text())
    for name in ("iPhone-Home", "iPhone-Multiview"):
        capture = next(
            a["exportedFileName"]
            for test in tests
            if test["testIdentifier"] == "TouchTests/testLandscapeMultiview()"
            for a in test["attachments"]
            if a["suggestedHumanReadableName"].startswith(name + "_")
            and not a["isAssociatedWithFailure"]
        )
        check(Path(capture).name == capture and capture.endswith(".png"), "Invalid screenshot")
        check((screens / capture).read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), "Missing screenshot")
        shutil.copy(screens / capture, out / (name + ".png"))
    manifest = dict(
        commit=sha,
        workflowRun=run,
        attempt=attempt,
        appVersion=version,
        build=inspection["build"],
        toolchain=Path("device/xcode").read_text().strip(),
        architecture=Path("device/architecture").read_text().strip(),
        minimumIOS="18.0",
        deviceFamily="iPhone",
        orientations=["landscapeLeft", "landscapeRight"],
        engines=[
            "AVPlayer (system)",
            "uv 0.13.9",
            "Python 3.12.14",
            "yt-dlp 2026.12.06 (optional)",
        ],
        signing="unsigned for external re-signing",
        upstreams=json.loads(Path("upstreams.lock.json").read_text()),
        tests=[
            "Swift package passed",
            "iPhone simulator touch, background and return, schedule and multiview tests passed",
            "Picture in Picture web command tests passed",
            "device binary and resource inspection passed",
            "companion archive tests passed",
        ],
        integrations=Path("apps/ios/IPHONE_SETUP.md").read_text(),
        deviceTest="Pending external re-signing and physical iPhone acceptance",
        assets={
            p.name: {"size": p.stat().st_size, "sha256": digest(p)}
            for p in out.iterdir()
        },
    )
    (out / "build-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (out / "SHA256SUMS").write_text(
        "".join(f"{digest(p)}  {p.name}\n" for p in sorted(out.iterdir()))
    )
    expected = {p.name: p for p in out.iterdir()}
    check(all(p.stat().st_size > 0 for p in expected.values()), "Empty asset")
    stamp = f"<!-- SportsDeck {repo} {tag} {sha} {run} {attempt} -->"
    notes = Path("release.md")
    notes.write_text(f"""SportsDeck {version} · iPhone · iOS 18 or later · Landscape

Download **{ipa.name}** and use your iOS signer. This is an unsigned iPhone device build.

Premium web feeds now open the iPhone fullscreen player when supported. Turn on **Start PiP Automatically** in iPhone Settings and swipe Home from that player. If direct Picture in Picture fails, SportsDeck tries the same fullscreen player. Support depends on the site and feed. Force-quitting ends playback.

Open **Settings → StreamEast Premium → Sign in with Google**. Approval returns you to Home. Premium fullscreen now hides the website header. Tap **Fill** for edge-to-edge video with some cropping or **Fit** for the whole picture. Select a game or **Watch Premium** to try Premium first. If sign-in repeats, choose **Premium playlist** in Settings and paste your private M3U + HLS link from My Account → IPTV. Real account approval and playback need testing with your subscription.

StreamEast game discovery uses EmbedSE. Use Servers to choose a team feed or Open in browser to try Safari. Online status does not guarantee video. Multiview requires native feeds. The Windows companion is optional.

[Installation and controls]({url}/blob/{sha}/apps/ios/IPHONE_SETUP.md) · [Source]({url}/tree/{sha}/apps/ios) · [Build and tests]({url}/actions/runs/{run})

The screenshots use offline test feeds. Signing, physical iPhone playback and provider access require separate verification.

{stamp}
""")

    def locate():
        releases = json.loads(
            command(
                "gh",
                "api",
                "--paginate",
                "--slurp",
                "repos/" + repo + "/releases?per_page=100",
            )
        )
        return next(
            (r for page in releases for r in page if r["tag_name"] == tag), None
        )

    release = locate()
    if not release:
        # Use the server's returned draft ID. The list endpoint can lag a write.
        release = api(
            "releases",
            "-X",
            "POST",
            "-f",
            "tag_name=" + tag,
            "-f",
            "target_commitish=" + sha,
            "-f",
            f"name=SportsDeck for iPhone {version} · Build {inspection['build']} · {sha[:12]}",
            "-F",
            "body=@" + str(notes),
            "-F",
            "draft=true",
            "-F",
            "prerelease=" + str(preview).lower(),
        )
    check(
        release
        and release["tag_name"] == tag
        and stamp in release["body"]
        and release["target_commitish"] == sha,
        "Release identity mismatch",
    )
    check(release["prerelease"] == preview, "Incorrect release type")
    rid = release["id"]

    def verify(asset, folder):
        name = asset["name"]
        check(
            name in expected
            and asset["state"] == "uploaded"
            and asset["size"] == expected[name].stat().st_size,
            "Unexpected asset " + name,
        )
        target = folder / name
        with target.open("wb") as output:
            subprocess.run(
                [
                    "gh",
                    "api",
                    f"repos/{repo}/releases/assets/{asset['id']}",
                    "-H",
                    "Accept: application/octet-stream",
                ],
                stdout=output,
                check=True,
            )
        check(
            digest(target) == digest(expected[name]),
            "Downloaded hash mismatch for " + name,
        )

    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        for asset in release["assets"]:
            verify(asset, folder)
        missing = [p for n, p in expected.items() if not (folder / n).exists()]
        if missing:
            check(release["draft"], "Published release incomplete")
            for asset in missing:
                dest = (
                    f"https://uploads.github.com/repos/{repo}/releases/{rid}/assets?"
                    + urllib.parse.urlencode({"name": asset.name})
                )
                req = urllib.request.Request(
                    dest,
                    data=asset.read_bytes(),
                    method="POST",
                    headers={
                        "Content-Type": "application/octet-stream",
                        "Authorization": "Bearer " + env["GH_TOKEN"],
                        "Accept": "application/vnd.github+json",
                    },
                )
                with urllib.request.urlopen(req, timeout=90) as response:
                    metadata = json.load(response)
                    check(
                        metadata["state"] == "uploaded"
                        and metadata["name"] == asset.name,
                        "Asset upload failed",
                    )
        for delay in (1, 2, 4, 8):
            time.sleep(delay)
            release = api(f"releases/{rid}")
            if len(release["assets"]) >= len(expected):
                break
        check(
            release["tag_name"] == tag
            and release["target_commitish"] == sha
            and stamp in release["body"],
            "Draft changed",
        )
        check(
            set(expected) == {a["name"] for a in release["assets"]},
            "Asset set mismatch",
        )
        for asset in release["assets"]:
            verify(asset, folder)
        command("sha256sum", "--version")
        subprocess.run(["sha256sum", "-c", "SHA256SUMS"], cwd=folder, check=True)
        command(sys.executable, "apps/ios/ci/validate.py", folder / ipa.name)
    if release["draft"]:
        release = api(
            f"releases/{rid}",
            "-X",
            "PATCH",
            "-F",
            "draft=false",
            "-F",
            "prerelease=" + str(preview).lower(),
            "-f",
            "make_latest=" + str(not preview).lower(),
        )
    check(not release["draft"], "Release still in draft")
    for delay in (1, 2, 4, 8):
        try:
            if verify_tag():
                break
        except subprocess.CalledProcessError:
            pass
        time.sleep(delay)
    else:
        raise RuntimeError("Published tag verification failed")
    with open(env["GITHUB_STEP_SUMMARY"], "a") as log:
        print(
            f"## SportsDeck for iPhone • unsigned for external re-signing\n[Repository]({url}) | [Run]({url}/actions/runs/{run}) | [Release]({release['html_url']})\n",
            file=log,
        )
        for asset in release["assets"]:
            print(f"- [{asset['name']}]({asset['browser_download_url']})", file=log)
    print(release["html_url"])


if __name__ == "__main__":
    publish()
