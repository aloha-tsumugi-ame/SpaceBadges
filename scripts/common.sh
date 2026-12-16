# Sourced by build/run/measure from the project directory.
app="$PWD/dist/SpaceBadges.app"
exe="$app/Contents/MacOS/SpaceBadges"
process_ids_for_executable() {
  # Match the executable path, never a shell command containing it.
  ps -ax -o pid= -o comm= | awk -v path="$1" '{ pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0 == path) print pid }'
}
agent_pid() {
  process_ids_for_executable "$exe"
}
verify_app() {
  [[ -x "$exe" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == local.spacebadges.agent ]] || {
    echo '固定 .app が不完全です。bash scripts/build.sh で修復してください。' >&2; return 1;
  }
  codesign --verify --strict "$app" || { echo 'ローカル署名の検証に失敗しました。' >&2; return 1; }
}
