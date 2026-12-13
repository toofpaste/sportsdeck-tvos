"""Use the pinned upstream guide CLI on a trusted site channel selection."""

import argparse, subprocess, shutil, tempfile
from pathlib import Path
from defusedxml import ElementTree

REVISION = "e259021d44d38c1a4042aee51293fe953842ad2b"
p = argparse.ArgumentParser()
p.add_argument("channels", type=Path)
p.add_argument("output", type=Path)
args = p.parse_args()
if args.output.exists():
    raise SystemExit("Choose an unused output path")
tree = ElementTree.fromstring(args.channels.read_bytes(), forbid_dtd=True)
if tree.tag != "channels" or not 1 <= len(tree) <= 100:
    raise SystemExit("Select 1 to 100 channels")
npm = shutil.which("npm")
if (
    not npm
    or int(subprocess.check_output(["node", "--version"], text=True)[1:].split(".")[0])
    < 22
):
    raise SystemExit("Use Node 24 LTS and npm")
with tempfile.TemporaryDirectory() as tmp:

    def run(*args):
        subprocess.run(args, cwd=tmp, check=True, timeout=1800)

    run("git", "init", "--quiet")
    run("git", "fetch", "--depth=1", "https://github.com/iptv-org/epg.git", REVISION)
    run("git", "checkout", "--detach", REVISION)
    shutil.copy(args.channels, Path(tmp) / "selected.channels.xml")
    run(npm, "ci")
    run(
        npm,
        "run",
        "grab",
        "--",
        "--channels=selected.channels.xml",
        "--output=selected.xml",
    )
    out = Path(tmp) / "selected.xml"
    if not out.exists() or out.stat().st_size < 100:
        raise SystemExit("No guide returned")
    shutil.copy(out, args.output)
