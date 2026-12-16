#!/bin/bash
set -eu -o pipefail
cd "$(dirname "$0")/.."
source scripts/common.sh
dir="$PWD/.local/fixtures"
mode="${1:-build}"
if [[ "$mode" == build ]]; then
  mkdir -p "$dir"
  swift build -c release --product BadgeFixture
  binary="$(swift build -c release --show-bin-path)/BadgeFixture"
fi
for variant in A B; do
  name="Badge $variant"
  app="$dir/$name.app"
  key=$(echo "$variant" | tr 'AB' 'ab')
  exe="$app/Contents/MacOS/BadgeFixture"
  if [[ "$mode" != build && ! -x "$exe" ]]; then
    echo "テストアプリがありません。bash scripts/fixtures.sh build を実行してください。" >&2
    exit 1
  fi
  case "$mode" in
    build)
      if [[ -n "$(process_ids_for_executable "$exe")" ]]; then
        echo "$name を先に終了してください。" >&2
        exit 1
      fi
      mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
      cp "$binary" "$exe"
      "$binary" --icon "$variant" "$dir/$variant.iconset"
      iconutil -c icns "$dir/$variant.iconset" -o "$app/Contents/Resources/Fixture.icns"
      plist="$app/Contents/Info.plist"
      cp Resources/Info.plist "$plist"
      plutil -replace CFBundleName -string "$name" "$plist"
      plutil -replace CFBundleExecutable -string BadgeFixture "$plist"
      plutil -replace CFBundleIdentifier -string "local.spacebadges.test.$key" "$plist"
      plutil -insert CFBundleIconFile -string Fixture.icns "$plist"
      plutil -remove LSUIElement "$plist"
      codesign --force --sign - --timestamp=none "$app"
      codesign --verify --strict "$app"
      "$exe" --verify
      ;;
    verify) codesign --verify --strict "$app"; "$exe" --verify ;;
    pair|trio)
      if [[ -n "$(process_ids_for_executable "$exe")" ]]; then
        echo "テスト用の $name を先に終了してください。" >&2
        exit 1
      fi
      count=1
      if [[ "$variant" == A && "$mode" == trio ]]; then count=2; fi
      output="$(mktemp "$dir/transition.XXXXXXXX")"
      open --stdout "$output" "$app" --args --fullscreen "$count"
      for attempt in {1..60}; do
        if grep -q "^fullscreen=$count$" "$output"; then break; fi
        sleep 0.2
      done
      if ! grep -q "^fullscreen=$count$" "$output"; then
        echo "$name の全画面遷移を確認できません。自作テストを終了します。" >&2
        bash scripts/fixtures.sh stop
        exit 1
      fi
      echo "$name ・ 全画面 $count 枚"
      ;;
    start) open "$app" ;;
    stop) "$exe" --close-owned ;;
    *) echo '使い方: bash scripts/fixtures.sh [build|verify|start|pair|trio|stop]' >&2; exit 2 ;;
  esac
done
