#!/bin/bash
set -euo pipefail
umask 077

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin"

VERSION="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
KEYRING="$SCRIPT_DIR/ffmpeg-release.gpg"
ROOT="$HOME/Library/Application Support/WalidsMusicDownloader/ffmpeg"

if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    echo "ERROR: Invalid release version"
    exit 1
fi

# Require the inherited native installer lock.
LOCK_FD="${WALIDS_INSTALLER_LOCK_FD:-}"

if [[ ! "$LOCK_FD" =~ ^[0-9]+$ ]] ||
   ! { true >&"$LOCK_FD"; } 2>/dev/null; then
    echo "ERROR: Launch through the native installer lock wrapper"
    exit 1
fi

mkdir -p "$ROOT/versions"

DEST="$ROOT/versions/$VERSION"

if [ -e "$DEST" ]; then
    echo "ERROR: Version directory already exists"
    exit 1
fi

WORK=""
STAGE=""

cleanup() {
    if [[ -n "$WORK" ]]; then
        rm -rf "$WORK"
    fi
    if [[ -n "$STAGE" ]]; then
        rm -rf "$STAGE"
    fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

WORK="$(mktemp -d /private/tmp/walids-ffmpeg.XXXXXX)"

cd "$WORK"

ARCHIVE="ffmpeg-$VERSION.tar.xz"
BASE="https://ffmpeg.org/releases"

echo "=== Downloading FFmpeg $VERSION ==="

/usr/bin/curl -fSL --retry 3 \
    --proto '=https' --proto-redir '=https' \
    "$BASE/$ARCHIVE" -o "$ARCHIVE"

/usr/bin/curl -fSL --retry 3 \
    --proto '=https' --proto-redir '=https' \
    "$BASE/$ARCHIVE.asc" -o "$ARCHIVE.asc"

echo "=== Verifying official signature ==="

mkdir -m 700 "$WORK/gpg"

/opt/homebrew/bin/gpgv \
    --homedir "$WORK/gpg" \
    --keyring "$KEYRING" \
    "$ARCHIVE.asc" "$ARCHIVE"

echo "=== Extracting verified source ==="

/usr/bin/tar -xf "$ARCHIVE"

cd "ffmpeg-$VERSION"

echo "=== Configuring native ARM64 build ==="

./configure \
    --prefix="$WORK/install" \
    --arch=arm64 \
    --target-os=darwin \
    --cc=clang \
    --enable-static \
    --disable-shared \
    --disable-autodetect \
    --disable-debug \
    --disable-doc \
    --disable-ffplay \
    --enable-ffmpeg \
    --enable-ffprobe \
    --enable-audiotoolbox \
    --enable-videotoolbox \
    --enable-securetransport \
    --enable-neon

echo "=== Compiling FFmpeg ==="

make -j"$(sysctl -n hw.logicalcpu)"
make install

BIN="$WORK/install/bin"

echo "=== Verifying installed version ==="

ACTUAL=$("$BIN/ffmpeg" -version |
    awk 'NR==1 {print $3}')

[ "$ACTUAL" = "$VERSION" ]

PROBE=$("$BIN/ffprobe" -version |
    awk 'NR==1 {print $3}')

[ "$PROBE" = "$VERSION" ]

echo "=== Verifying dependencies ==="

otool -L "$BIN/ffmpeg" "$BIN/ffprobe" > "$WORK/deps"

if grep -E '^[[:space:]]+(/opt/homebrew|/usr/local|@rpath|@loader_path|@executable_path)' "$WORK/deps"; then
    echo "ERROR: Unexpected external dependencies"
    exit 1
fi

echo "=== Testing HTTPS support ==="

"$BIN/ffmpeg" -protocols > "$WORK/protocols" 2>&1

grep -Eq '^[[:space:]]+https$' "$WORK/protocols"
grep -Eq '^[[:space:]]+tls$' "$WORK/protocols"

echo "=== Testing audio conversion ==="

"$BIN/ffmpeg" -v error \
    -f lavfi \
    -i "sine=frequency=1000:duration=2" \
    -c:a flac "$WORK/test.flac"

"$BIN/ffmpeg" -v error \
    -i "$WORK/test.flac" \
    -c:a aac "$WORK/test.m4a"

"$BIN/ffprobe" -v error \
    -show_entries stream=codec_name,sample_rate \
    "$WORK/test.m4a"

echo "=== Signing binaries ==="

codesign --force --sign - "$BIN/ffmpeg"
codesign --force --sign - "$BIN/ffprobe"

codesign --verify --strict "$BIN/ffmpeg"
codesign --verify --strict "$BIN/ffprobe"

echo "=== Staging verified update ==="

STAGE="$(mktemp -d "$ROOT/versions/.staging.XXXXXX")"

mkdir -p "$STAGE/bin"

cp -p "$BIN/ffmpeg" "$BIN/ffprobe" "$STAGE/bin/"

printf '%s\n' "$VERSION" > "$STAGE/version.txt"

codesign --verify --strict "$STAGE/bin/ffmpeg"
codesign --verify --strict "$STAGE/bin/ffprobe"

if [[ -e "$DEST" || -L "$DEST" ]]; then
    echo "ERROR: Destination already exists"
    exit 1
fi

mv "$STAGE" "$DEST"
STAGE=""

echo "SUCCESS: FFmpeg $VERSION verified and staged"
echo "LOCATION: $DEST"
