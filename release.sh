#!/bin/bash
# Publishes one signed app update: builds the app, zips it, and writes a signed appcast.xml.
# After it runs, upload the ZIP to a GitHub Release and commit appcast.xml.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
REPOSITORY="${SHIELD_GITHUB_REPOSITORY:-AMDesign0/security-shield}"
VERSION="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$ROOT/Resources/Info.plist")"
ZIP_NAME="SecurityShield-$VERSION.zip"
DIST="$ROOT/dist"
TAG="v$VERSION"

cd "$ROOT"
"./build.sh" release

/bin/rm -rf "$DIST"
/bin/mkdir -p "$DIST"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "build/Security Shield.app" "$DIST/$ZIP_NAME"

"$ROOT/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" \
    --download-url-prefix "https://github.com/$REPOSITORY/releases/download/$TAG/" \
    -o "$ROOT/appcast.xml" "$DIST"

cat <<EOF

Wrote appcast.xml for $VERSION.
1. Create release $TAG and upload $DIST/$ZIP_NAME:
   gh release create $TAG "$DIST/$ZIP_NAME" --title "Security Shield $VERSION"
2. Commit and push appcast.xml to main:
   git add appcast.xml && git commit -m "Release $VERSION" && git push
EOF
