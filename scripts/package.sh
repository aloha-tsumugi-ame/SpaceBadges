#!/bin/bash
# Build a Universal ZIP without replacing the running copy or publishing anything.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/signing.sh
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
name="SpaceBadges-v$version-macOS-universal.zip"
mkdir -p .build dist/releases
stage="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
trap 'rm -r "$stage"' EXIT
folder="$stage/SpaceBadges"
bundle="$folder/SpaceBadges.app"
exe="$bundle/Contents/MacOS/SpaceBadges"
mkdir -p "$bundle/Contents/MacOS"
# Avoid embedding random scratch paths in UUID inputs before stripping.
for arch in arm64 x86_64; do
  args=(-c release -Xswiftc -gnone --arch "$arch" --scratch-path "$stage/build-$arch")
  swift build "${args[@]}" --product SpaceBadges
  bin="$(swift build "${args[@]}" --show-bin-path)"
  xcrun strip -S -o "$stage/$arch" "$bin/SpaceBadges"
done
xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$exe"
chmod 755 "$exe"
xcrun lipo "$exe" -verify_arch arm64 x86_64
if LC_ALL=C grep -aEq '/Users/|/var/folders/|/private/tmp/|\.build/' "$exe"; then
  echo '実行ファイルにビルド用のパスが残っています。' >&2
  exit 1
fi
cp Resources/Info.plist "$bundle/Contents/Info.plist"
cp Resources/README.txt "$folder/README.txt"
cp LICENSE "$folder/LICENSE.txt"
sign_spacebadges_bundle "$bundle"
warn_spacebadges_signature_change "$PWD/dist/SpaceBadges.app" "$bundle"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$folder" "$stage/$name"
ditto -x -k "$stage/$name" "$stage/check"
check="$stage/check/SpaceBadges/SpaceBadges.app"
codesign --verify --all-architectures --strict --deep "$check"
cmp "$exe" "$check/Contents/MacOS/SpaceBadges"
(cd "$stage" && shasum -a 256 "$name" > "$name.sha256")
mv "$stage/$name" "$stage/$name.sha256" dist/releases/
(cd dist/releases && shasum -a 256 -c "$name.sha256")
echo "$PWD/dist/releases/$name"
