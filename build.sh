#!/bin/bash
# Builds Security Shield and wraps the binary in a menu bar app bundle.
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
REPOSITORY="${SHIELD_GITHUB_REPOSITORY:-AMDesign0/security-shield}"
UPDATE_KEY="${SHIELD_UPDATE_PUBLIC_KEY:-QRDfGToI8cMVqp+7LuYoPeBjnsocJC13TTu1NgG8Q8Y=}"
IDENTITY="${SHIELD_SIGNING_IDENTITY:--}"

if [[ -n "$REPOSITORY" || -n "$UPDATE_KEY" ]]; then
    if [[ ! "$REPOSITORY" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ || "${REPOSITORY#*/}" == '.' || "${REPOSITORY#*/}" == '..' ]]; then
        echo 'Set SHIELD_GITHUB_REPOSITORY to the official GitHub owner/repository.' >&2
        exit 1
    fi
    if [[ ! "$UPDATE_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
        echo 'Set SHIELD_UPDATE_PUBLIC_KEY to the Sparkle Ed25519 public key.' >&2
        exit 1
    fi
fi

cd "$ROOT"
swift build -c "$CONFIG" --product SecurityShield
BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)"

APP="$ROOT/build/Security Shield.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"

cp "$BIN_PATH/SecurityShield" "$APP/Contents/MacOS/SecurityShield"
PLIST="$APP/Contents/Info.plist"
cp "$ROOT/Resources/Info.plist" "$PLIST"

ICON="$ROOT/security shield.icon"
ICON_PLIST="$(/usr/bin/mktemp -t shield-icon)"
trap '/bin/rm -f "$ICON_PLIST"' EXIT
xcrun actool --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target "$(/usr/bin/plutil -extract LSMinimumSystemVersion raw -o - "$PLIST")" \
    --app-icon "$(basename "$ICON" .icon)" --output-partial-info-plist "$ICON_PLIST" "$ICON"
for ICON_KEY in CFBundleIconName CFBundleIconFile; do
    /usr/bin/plutil -insert "$ICON_KEY" -string "$(/usr/bin/plutil -extract "$ICON_KEY" raw -o - "$ICON_PLIST")" "$PLIST"
done

SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
/usr/bin/ditto "$ROOT/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$SPARKLE"

if [[ -n "$REPOSITORY" ]]; then
    /usr/bin/plutil -insert SUFeedURL -string "https://raw.githubusercontent.com/$REPOSITORY/main/appcast.xml" "$PLIST"
    /usr/bin/plutil -insert SUPublicEDKey -string "$UPDATE_KEY" "$PLIST"
fi

if [[ "$IDENTITY" == '-' ]]; then
    /usr/bin/codesign --force --sign - "$APP"
else
    /usr/bin/codesign --force --sign "$IDENTITY" --options runtime --timestamp "$SPARKLE"
    /usr/bin/codesign --force --sign "$IDENTITY" --options runtime --timestamp "$APP"
fi

echo "Built: $APP"
