#!/usr/bin/env bash
set -euo pipefail
source scripts/ci/toolchain.env
export VERSION
python3 scripts/ci/release.py
