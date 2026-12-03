#!/bin/sh
# Fetches the ONNX Runtime iOS xcframework (MIT) used by the optional Kokoro voice.
# Source: Microsoft's official NuGet package Microsoft.ML.OnnxRuntime 1.32.0 on nuget.org.
# The package and the xcframework inside it are pinned by SHA-256; nothing is built from a mirror.
# Output: ios/BestWishes/Vendor/onnxruntime.xcframework (git-ignored). Safe to re-run.
set -eu
cd "$(dirname "$0")/.."
VERSION=1.32.0
NUPKG_SHA256=a9150bc2992cbbb6722070da9910e1ffa989a8bfc67bdd5bb8e745ca755641db
ZIP_SHA256=339162cb352a4220321548b8387bc753e1b845633106c8c9cb9791ef2668b65e
DEST=BestWishes/Vendor
if [ -f "$DEST/onnxruntime.xcframework/Info.plist" ] && [ -f "$DEST/.version-$VERSION" ]; then
  echo "onnxruntime $VERSION already present"; exit 0
fi
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
curl -fsSL -o "$TMP/ort.nupkg" "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$VERSION/microsoft.ml.onnxruntime.$VERSION.nupkg"
echo "$NUPKG_SHA256  $TMP/ort.nupkg" | shasum -a 256 -c -
unzip -q -o -j "$TMP/ort.nupkg" runtimes/ios/native/onnxruntime.xcframework.zip -d "$TMP"
echo "$ZIP_SHA256  $TMP/onnxruntime.xcframework.zip" | shasum -a 256 -c -
rm -rf "$DEST"; mkdir -p "$DEST"
unzip -q "$TMP/onnxruntime.xcframework.zip" -d "$DEST"
touch "$DEST/.version-$VERSION"
echo "onnxruntime $VERSION ready in ios/$DEST"
