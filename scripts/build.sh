#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/signing.sh
source scripts/common.sh
mode="${1:-normal}"
case "$mode" in
  normal|--clean|--prepare|--prepared|--restore) ;;
  *) echo '使い方: bash scripts/build.sh [--clean|--prepare|--prepared|--restore]' >&2; exit 2 ;;
esac
if [[ "$mode" != --prepare && -n "$(agent_pid)" ]]; then
  echo '実行中の検証ビルドを保護しました。SpaceBadgesから終了するか bash scripts/run.sh --stop を実行してください。' >&2
  exit 1
fi
if [[ -e "$app" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != local.spacebadges.agent ]]; then
  echo '出力先に別のアプリが存在します。上書きしません。' >&2
  exit 1
fi
mkdir -p dist .build .local
stage="$(mktemp -d "$PWD/.build/pack.XXXXXXXX")"
trap 'rm -r "$stage"' EXIT
bundle="$stage/SpaceBadges.app"
if [[ "$mode" == --prepared || "$mode" == --restore ]]; then
  archive=.local/prepared.zip
  if [[ "$mode" == --restore ]]; then archive=.local/previous.zip; fi
  if [[ ! -f "$archive" ]]; then echo '指定したローカルビルドの保存ファイルがありません。' >&2; exit 1; fi
  ditto -x -k "$archive" "$stage"
else
  # Random scratch paths in debug data can change the linked UUID and ad hoc identity.
  args=(-c release -Xswiftc -gnone)
  if [[ "$mode" == --clean || "$mode" == --prepare ]]; then args+=(--scratch-path "$stage/swiftpm"); fi
  swift build "${args[@]}" --product SpaceBadges
  bin="$(swift build "${args[@]}" --show-bin-path)"
  mkdir -p "$bundle/Contents/MacOS"
  cp Resources/Info.plist "$bundle/Contents/Info.plist"
  cp "$bin/SpaceBadges" "$bundle/Contents/MacOS/SpaceBadges"
  sign_spacebadges_bundle "$bundle"
fi
plutil -lint "$bundle/Contents/Info.plist"
[[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" == local.spacebadges.agent ]]
codesign --verify --all-architectures --deep --strict "$bundle"
warn_spacebadges_signature_change "$app" "$bundle"
if [[ "$mode" == --prepare ]]; then
  ditto -c -k --keepParent "$bundle" "$stage/prepared.zip"
  mv "$stage/prepared.zip" .local/prepared.zip
  echo '署名済みの修正候補を .local/prepared.zip に保存しました。固定アプリは変更していません。'
  shasum -a 256 "$bundle/Contents/MacOS/SpaceBadges"
  exit 0
fi
if [[ -e "$app" ]]; then
  if cmp -s "$exe" "$bundle/Contents/MacOS/SpaceBadges" &&
     cmp -s "$app/Contents/Info.plist" "$bundle/Contents/Info.plist" &&
     codesign --verify --all-architectures --deep --strict "$app"; then
    echo '同じ署名済みビルドです。現在のアプリと復元用のバックアップを保持しました。'
    echo "$app"
    shasum -a 256 "$exe"
    exit 0
  fi
  if [[ "$mode" != --restore ]]; then
    ditto -c -k --keepParent "$app" "$stage/previous.zip"
    mv "$stage/previous.zip" .local/previous.zip
  fi
  mv "$app" "$stage/previous.app"
fi
if ! mv "$bundle" "$app" || ! verify_app; then
  if [[ -e "$app" ]]; then mv "$app" "$stage/failed.app"; fi
  if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$app"; fi
  exit 1
fi
echo "$app"
shasum -a 256 "$exe"
