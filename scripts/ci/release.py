"""Publish an already tested pair of run artifacts. All GH inputs are argv values."""

from pathlib import Path
import time, urllib.request, urllib.parse
import subprocess, hashlib, json, os, sys, re, shutil, tempfile


def check(test, why):
    if not test:
        raise RuntimeError(why)


def command(*args):
    return subprocess.check_output(list(map(str, args)), text=True).strip()


def digest(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def identity(ref, sha, run, attempt):
    if ref.startswith("refs/tags/"):
        tag = ref[10:]
        number = r"(?:0|[1-9][0-9]*)"
        part = rf"(?:{number}|[0-9]*[A-Za-z-][0-9A-Za-z-]*)"
        match = re.fullmatch(
            rf"v{number}\.{number}\.{number}(-{part}(?:\.{part})*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?",
            tag,
        )
        check(match, "Invalid SemVer tag")
        return tag, bool(match[1])
    check(ref == "refs/heads/main", "Choose main or a version tag")
    return f"build-{sha[:12]}-{run}-{attempt}", True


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
    tag, preview = identity(ref, sha, run, attempt)

    def api(path, *args):
        return json.loads(command("gh", "api", "repos/" + repo + "/" + path, *args))

    def verify_tag():
        return api("commits/" + tag)["sha"] == sha

    if ref.startswith("refs/tags/"):
        check(verify_tag(), "Version tag targets another commit")
        check(
            tag.split("-")[0].split("+")[0] == "v" + version,
            "Bump project version before tagging",
        )
    out = Path("deliverables")
    out.mkdir()
    ipa = Path("device") / f"SportsDeck-{version}-{sha[:12]}-tvos-unsigned.ipa"
    hub = Path("bundle") / f"SportsDeck-Hub-{version}.zip"
    inspection = json.loads(command(sys.executable, "scripts/ci/validate-ipa.py", ipa))
    check(
        inspection == json.loads(Path("device/inspection.json").read_text()),
        "Device inspection differs",
    )
    check(
        digest(hub) == Path("bundle/hub.sha256").read_text().strip(),
        "Hub checksum mismatch",
    )
    for item in (ipa, hub, Path("THIRD_PARTY_NOTICES.txt"), Path("SETUP.md")):
        shutil.copy(item, out / item.name)
    # xcresulttool exports UUID filenames. Only ship the named, synthetic UI fixture.
    screens = Path("screens")
    tests = json.loads((screens / "manifest.json").read_text())
    capture = next(
        a["exportedFileName"]
        for test in tests
        if test["testIdentifier"] == "RemoteTests/testHomeAndRemote()"
        for a in test["attachments"]
        if a["suggestedHumanReadableName"].startswith("SportsDeck-Home_")
        and not a["isAssociatedWithFailure"]
    )
    check(Path(capture).name == capture and capture.endswith(".png"), "Invalid screenshot")
    check((screens / capture).read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), "Missing screenshot")
    shutil.copy(screens / capture, out / "SportsDeck-Home.png")
    manifest = dict(
        commit=sha,
        workflowRun=run,
        attempt=attempt,
        appVersion=version,
        build=inspection["build"],
        toolchain=Path("device/xcode").read_text().strip(),
        architecture=Path("device/architecture").read_text().strip(),
        minimumTVOS="18.0",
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
            "tvOS simulator remote UI passed",
            "device binary and resource inspection passed",
            "companion archive tests passed",
            "Windows bootstrap passed",
        ],
        integrations=Path("docs/INTEGRATIONS.md").read_text(),
        deviceTest="Pending external re-signing and physical Apple TV acceptance",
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
    notes.write_text(f"""SportsDeck {version} for Apple TV • tvOS 18 or later

Open **Settings → StreamEast Premium → Sign in with Google**. Approve this device on the StreamEast activation page, then choose **StreamEast Premium** on a game to select a member feed. If you already approved the TV, start with **Try again** on the error screen. Press **Right** for a new code or **Up** to change websites. The TV can load the schedule separately while StreamEast checks your membership on the game page. Real account approval and playback need testing with your subscription.

Press Select to bring up **Mute**, **Unmute** and **Fullscreen**. Back restores the controls in fullscreen. SportsDeck requests sound after playback begins and keeps a manual mute across server changes.

Download **{ipa.name}** for your external signer. This device build is unsigned. Install the hub on Windows for phone setup, server integrations and web video. StreamEast game discovery via EmbedSE and NBA, MLB, NHL and NFL schedules run on the TV without the hub. Choose Watch StreamEast, then Servers for team feeds. The TV tries the mobile player first. A format error switches player mode once. Use Player to see available video capabilities or Open on phone to scan a QR code. Online server counts do not guarantee video. Multiview uses native feeds. Find NFL RedZone under Sports → NFL. A compatible authorized feed is required for in-app playback. Update the companion for community link imports. Sportsurge may require browser verification.

This is a development build. Physical playback, signing and third-party servers still need validation. Read [setup]({url}/blob/{sha}/SETUP.md) and the [integration matrix]({url}/blob/{sha}/docs/INTEGRATIONS.md) before installing.

[Source commit]({url}/commit/{sha}) · [Build and tests]({url}/actions/runs/{run})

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
            "name=SportsDeck " + tag,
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
        command(sys.executable, "scripts/ci/validate-ipa.py", folder / ipa.name)
    if release["draft"]:
        if ref.startswith("refs/tags/"):
            check(verify_tag(), "Tag moved")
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
            f"## SportsDeck • unsigned for external re-signing\n[Repository]({url}) | [Run]({url}/actions/runs/{run}) | [Release]({release['html_url']})\n",
            file=log,
        )
        for asset in release["assets"]:
            print(f"- [{asset['name']}]({asset['browser_download_url']})", file=log)
    print(release["html_url"])


if __name__ == "__main__":
    publish()
