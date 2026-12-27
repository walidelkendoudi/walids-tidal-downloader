#!/bin/bash
set -e
cd "$HOME/tiddl-mac-swift"

echo "▶ Building release binary…"
swift build -c release

APP="dist/Walid's Tidal Downloader.app"
rm -rf "$APP" "dist/TiddlMac.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/TiddlMac "$APP/Contents/MacOS/TiddlMac"
cp Info.plist "$APP/Contents/Info.plist"

# APP_ICON_INTEGRATION_V1
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Assets/AppIcon.png "$APP/Contents/Resources/AppIcon.png"
echo "Icon successfully embedded"


# Embed standalone FFmpeg engine
mkdir -p "$APP/Contents/Resources/bin"

cp vendor/ffmpeg/bin/ffmpeg "$APP/Contents/Resources/bin/"
cp vendor/ffmpeg/bin/ffprobe "$APP/Contents/Resources/bin/"

chmod 755 "$APP/Contents/Resources/bin/ffmpeg"
chmod 755 "$APP/Contents/Resources/bin/ffprobe"

echo "✔ Embedded FFmpeg and FFprobe"

# Embed secure FFmpeg updater
mkdir -p "$APP/Contents/Resources/updater"

cp vendor/updater/update-ffmpeg.sh \
    "$APP/Contents/Resources/updater/"

cp vendor/updater/ffmpeg-release.gpg \
    "$APP/Contents/Resources/updater/"

chmod 755 "$APP/Contents/Resources/updater/update-ffmpeg.sh"
chmod 644 "$APP/Contents/Resources/updater/ffmpeg-release.gpg"

echo "✔ Embedded secure FFmpeg updater"

# Embed tiddl updater
cp vendor/updater/update-tiddl.sh "$APP/Contents/Resources/updater/"
chmod 755 "$APP/Contents/Resources/updater/update-tiddl.sh"
echo "✔ Embedded tiddl updater"

cp vendor/updater/installer-lock.py "$APP/Contents/Resources/updater/"
chmod 755 "$APP/Contents/Resources/updater/installer-lock.py"
echo "✔ Embedded native installer lock wrapper"



# Embed portable Python runtime
mkdir -p "$APP/Contents/Resources/python"

rsync -a vendor/python-runtime/ \
    "$APP/Contents/Resources/python/"

# Verify embedded tiddl before signing
"$APP/Contents/Resources/python/bin/python3.13" \
    -I -B -c 'import importlib.metadata; from tiddl.cli.app import app; print("✔ Embedded tiddl:", importlib.metadata.version("tiddl"))'

echo "✔ Embedded portable Python runtime"




# Synchronize application version with installed tiddl
VERSION=$("$APP/Contents/Resources/python/bin/python3.13" -I -B -c 'import importlib.metadata; print(importlib.metadata.version("tiddl"))')

if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    echo "ERROR: Unable to detect tiddl version"
    exit 1
fi

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"

/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"

echo "✔ Application version synchronized: $VERSION"


echo "▶ Recording factory engine versions..."

FACTORY_TIDDL=$("$APP/Contents/Resources/python/bin/python3.13" -I -B -c 'import importlib.metadata; print(importlib.metadata.version("tiddl"))')

FACTORY_FFMPEG=$("$APP/Contents/Resources/bin/ffmpeg" -version | awk 'NR==1 {print $3}')

FACTORY_FFPROBE=$("$APP/Contents/Resources/bin/ffprobe" -version | awk 'NR==1 {print $3}')

[[ "$FACTORY_TIDDL" =~ ^[0-9]+(\.[0-9]+)+$ ]]
[[ "$FACTORY_FFMPEG" =~ ^[0-9]+(\.[0-9]+)+$ ]]
[[ "$FACTORY_FFMPEG" = "$FACTORY_FFPROBE" ]]

METADATA="$APP/Contents/Resources/FactoryEngineVersions.plist"

/usr/libexec/PlistBuddy \
    -c "Add :tiddl string $FACTORY_TIDDL" \
    -c "Add :ffmpeg string $FACTORY_FFMPEG" \
    -c "Add :ffprobe string $FACTORY_FFPROBE" \
    "$METADATA"

echo "✔ Factory tiddl: $FACTORY_TIDDL"
echo "✔ Factory FFmpeg: $FACTORY_FFMPEG"
echo "✔ Factory FFprobe: $FACTORY_FFPROBE"

# CUSTOM_AUDIO_HOOKS_V1
mkdir -p "$APP/Contents/Resources/custom"
cp vendor/custom/*.py "$APP/Contents/Resources/custom/"
chmod 644 "$APP/Contents/Resources/custom/"*.py
echo "✔ Embedded custom audio metadata modules"

codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo ""
echo "✅ Built: $(pwd)/$APP"
