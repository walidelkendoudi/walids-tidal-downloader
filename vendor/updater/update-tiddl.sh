#!/bin/bash
set -euo pipefail
umask 077

export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

VERSION="${1:-}"
PYTHON="${2:-}"

ROOT="$HOME/Library/Application Support/WalidsMusicDownloader/tiddl"

if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    echo "ERROR: Invalid version"
    exit 1
fi

if [[ ! -x "$PYTHON" ]]; then
    echo "ERROR: Embedded Python unavailable"
    exit 1
fi

mkdir -p "$ROOT/versions" "$ROOT/logs"

DEST="$ROOT/versions/$VERSION"

if [[ -e "$DEST" ]]; then
    echo "ERROR: Version already exists"
    exit 1
fi

# Native lock is inherited from installer-lock.py.
LOCK_FD="${WALIDS_INSTALLER_LOCK_FD:-}"

if [[ ! "$LOCK_FD" =~ ^[0-9]+$ ]] ||
   ! { true >&"$LOCK_FD"; } 2>/dev/null; then
    echo "ERROR: Launch through the native installer lock wrapper"
    exit 1
fi

WORK=""

cleanup() {
    if [[ -n "$WORK" ]]; then
        rm -rf "$WORK"
    fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

WORK="$(mktemp -d "$ROOT/versions/.staging.XXXXXX")"

echo "=== Installing tiddl $VERSION ==="

/usr/bin/env -i \
    HOME="$HOME" \
    PATH="$PATH" \
    PIP_CONFIG_FILE=/dev/null \
    "$PYTHON" -I -B -m pip --isolated install \
    --disable-pip-version-check \
    --no-cache-dir \
    --index-url https://pypi.org/simple \
    --only-binary=:all: \
    --ignore-installed \
    --report "$WORK/install-report.json" \
    --target "$WORK/packages" \
    "tiddl==$VERSION"

echo "=== Verifying isolated engine ==="

"$PYTHON" -I -B -S - \
    "$WORK/packages" "$VERSION" <<'PY'
import sys
import ssl
import importlib.metadata as metadata
from pathlib import Path

target = Path(sys.argv[1]).resolve()
expected = sys.argv[2]

sys.path.insert(0, str(target))

import tiddl
import aiohttp
import pydantic
import typer
import requests

from tiddl.cli.app import app

for module in [tiddl, aiohttp, pydantic, typer, requests]:
    location = Path(module.__file__).resolve()
    assert location.is_relative_to(target), location
    print("Verified:", module.__name__)

actual = metadata.version("tiddl")
assert actual == expected, (actual, expected)

print("Version:", actual)
print("SSL:", ssl.OPENSSL_VERSION)
PY

echo "=== Testing CLI ==="

for COMMAND in main auth download; do
    "$PYTHON" -I -B -S -c '
import sys
sys.path.insert(0, sys.argv.pop(1))
from tiddl.cli.app import app
app()
' "$WORK/packages" \
    $([ "$COMMAND" = main ] || printf '%s' "$COMMAND") \
    --help > /dev/null

    echo "Verified CLI: $COMMAND"
done

echo "=== Verifying native libraries ==="

while IFS= read -r -d '' LIBRARY; do
    /usr/bin/codesign --force --sign - "$LIBRARY"
    /usr/bin/codesign --verify --strict "$LIBRARY"
done < <(
    find "$WORK/packages" -type f \
    \( -name '*.so' -o -name '*.dylib' \) -print0
)

echo "=== Staging verified update ==="

printf '%s\n' "$VERSION" > "$WORK/version.txt"

mv "$WORK" "$DEST"
WORK=""

echo "SUCCESS: tiddl $VERSION verified and staged"
echo "LOCATION: $DEST"
