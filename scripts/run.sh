#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/common.sh
if [[ ! -e "$app" ]]; then
  if [[ "${1:-}" == --stop ]]; then exit 0; fi
  bash scripts/build.sh
fi
verify_app
case "${1:-}" in
  --stop) swift scripts/stop.swift ;;
  --read-only|--single|--all|--inspect)
    if [[ "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" -lt 2 ]]; then
      echo 'この診断コマンドはビルド2以降用です。起動中のビルドはそのままにします。' >&2
      exit 1
    fi
    if [[ "$1" == --inspect ]]; then
      umask 077
      mkdir -p .local
      report="$(mktemp "$PWD/.local/inspect.XXXXXXXX")"
      trap 'rm "$report"' EXIT
      open -n -g -W --stdout "$report" "$app" --args --inspect
      cat "$report"
      grep -q '^gui=' "$report"
    else
      if ! bash scripts/run.sh --check | grep -q '^gui=true .*trusted=true'; then
        echo '診断にはログイン済みの画面と本体のアクセシビリティ許可が必要です。' >&2
        exit 1
      fi
      swift scripts/stop.swift
      open -g "$app" --args "$1"
      echo '本体を指定した30秒診断で再起動しました。'
    fi
    ;;
  --check|--preview|--control-test|--diagnostic-test)
    umask 077
    mkdir -p .local
    report="$(mktemp "$PWD/.local/run.XXXXXXXX")"
    trap 'rm "$report"' EXIT
    open -n -g -W --stdout "$report" "$app" --args "$1"
    cat "$report"
    case "$1" in
      --preview) grep -q '^preview=ok' "$report" && test -s .local/preview.png || exit 1; echo "$PWD/.local/preview.png" ;;
      --control-test) grep -q '^controls=pass quit=observed' "$report" || exit 1 ;;
      --diagnostic-test) grep -q '^replay=pass' "$report" || exit 1 ;;
      --check) grep -q '^gui=' "$report" || exit 1 ;;
    esac
    ;;
  "")
    if [[ -z "$(agent_pid)" ]]; then open -g "$app"; fi
    for i in {1..25}; do
      pid="$(agent_pid)"
      if [[ -n "$pid" ]]; then echo "SpaceBadges 起動中 (PID $pid) ・ メニューバーの SpaceBadges を確認してください。"; exit 0; fi
      sleep 0.2
    done
    echo '起動を確認できません。ログイン・ロック解除状態と署名を確認してください。' >&2
    exit 1
    ;;
  *) echo '使い方: bash scripts/run.sh [--check|--preview|--control-test|--diagnostic-test|--inspect|--read-only|--single|--all|--stop]' >&2; exit 2 ;;
esac
