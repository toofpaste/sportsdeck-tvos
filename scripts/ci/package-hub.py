import hashlib, sys, zipfile, os, tempfile, subprocess, json
from pathlib import Path

out = Path("bundle")
out.mkdir()
file = out / "SportsDeck-Hub-0.1.0.zip"
paths = [
    Path(name)
    for name in [
        "Start.cmd",
        "SETUP.md",
        "THIRD_PARTY_NOTICES.txt",
        "upstreams.lock.json",
        "docs/WINDOWS_SETUP.md",
        "docs/INTEGRATIONS.md",
        "docs/PRIVACY_AND_DIAGNOSTICS.md",
        "deploy/compose.yml",
        "services/hub/pyproject.toml",
        "services/hub/uv.lock",
        "services/hub/.python-version",
    ]
]
for pattern in [
    "services/hub/*.py",
    "services/hub/static/*",
    "scripts/windows/*.ps1",
    "deploy/*.py",
    "services/hub/tests/test_*.py",
]:
    paths.extend(Path(".").glob(pattern))
with zipfile.ZipFile(file, "x", compression=zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(paths):
        if not path.is_file() or path.is_symlink() or not path.stat().st_size:
            raise ValueError(path)
        info = zipfile.ZipInfo(path.as_posix())
        info.compress_type = zipfile.ZIP_DEFLATED
        archive.writestr(info, path.read_bytes())
with tempfile.TemporaryDirectory() as scratch, zipfile.ZipFile(file) as archive:
    if archive.testzip() or not {
        "Start.cmd",
        "services/hub/hub.py",
        "services/hub/static/index.html",
        "services/hub/static/app.js",
        "scripts/windows/Bootstrap.ps1",
    }.issubset(archive.namelist()):
        raise ValueError("Incomplete hub")
    archive.extractall(scratch)
    subprocess.run(
        [sys.executable, "-m", "pytest", "-q"],
        cwd=Path(scratch) / "services/hub",
        check=True,
    )
digest = hashlib.sha256(file.read_bytes()).hexdigest()
(out / "hub.sha256").write_text(digest)
print(file, digest)
