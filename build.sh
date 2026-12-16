#!/bin/bash
set -eo pipefail

cd "$(dirname "$0")"

# Swift Build compiles MLX shaders and uses the checked-in dependency pins.
swift build --build-system swiftbuild --force-resolved-versions
PRODUCTS=$(swift build --build-system swiftbuild --show-bin-path)
DESTINATION="$PRODUCTS/Xena.app"
test -s "$PRODUCTS/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib"
# Keep macOS permissions tied to a developer identity, not a changing binary hash.
identity=${XENA_SIGNING_IDENTITY:-}
if [[ -z "$identity" ]]; then
    candidates=$(security find-identity -v -p codesigning | awk '/"Apple Development: / {print $2}')
    if [[ -n "$candidates" && "$candidates" != *$'\n'* ]]; then
        identity=$candidates
    elif [[ -n "$candidates" ]]; then
        echo "Multiple Apple Development identities. Set XENA_SIGNING_IDENTITY to the desired certificate hash." >&2
        exit 1
    elif [[ -d "$DESTINATION" ]] && codesign -dvv "$DESTINATION" 2>&1 | grep -q '^Authority='; then
        echo "No Apple Development identity found. Set XENA_SIGNING_IDENTITY rather than replacing the signed build." >&2
        exit 1
    else
        identity=-
    fi
fi
if [[ "$identity" == - ]]; then
    echo "Ad hoc build: macOS may ask for microphone and Keychain access again after code changes. See README for signing setup." >&2
fi

staging=$(mktemp -d "$PRODUCTS/.xena-build.XXXXXXXX")
trap 'rm -rf "$staging"' EXIT
APP_DIR="$staging/Xena.app"
RESOURCES="$APP_DIR/Contents/Resources"
mkdir -p "$APP_DIR/Contents/MacOS" "$RESOURCES"
cp "$PRODUCTS/Xena" "$APP_DIR/Contents/MacOS/"
cp -R "$PRODUCTS"/*.bundle "$RESOURCES/"
cp Resources/AppIcon.icns "$RESOURCES/"

# Copy Info.plist and substitute secrets from xcconfig
cp Sources/Xena/Info.plist "$APP_DIR/Contents/"
if [ -f "Secrets.xcconfig" ]; then
    _client_id=$(sed -n 's/^GOOGLE_CLIENT_ID *= *//p' Secrets.xcconfig | xargs)
    _client_secret=$(sed -n 's/^GOOGLE_CLIENT_SECRET *= *//p' Secrets.xcconfig | xargs)
    if [ -n "$_client_id" ]; then
        plutil -replace GoogleClientID -string "$_client_id" "$APP_DIR/Contents/Info.plist"
    fi
    if [ -n "$_client_secret" ]; then
        plutil -replace GoogleClientSecret -string "$_client_secret" "$APP_DIR/Contents/Info.plist"
    fi
fi

codesign --force --deep --sign "$identity" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
rm -rf "$DESTINATION"
mv "$APP_DIR" "$DESTINATION"
echo "Build complete: $DESTINATION"
