# Shared by the local build and the universal package. An explicit signing
# failure must stop the build, never silently change the app's identity.
sign_spacebadges_bundle() {
  local bundle="$1"
  if [[ -n "${SPACEBADGES_SIGN_IDENTITY:-}" && "$SPACEBADGES_SIGN_IDENTITY" != "-" ]]; then
    codesign --force --sign "$SPACEBADGES_SIGN_IDENTITY" --options runtime "$bundle" || return 1
  else
    codesign --force --sign - --timestamp=none "$bundle" || return 1
  fi
  codesign --verify --all-architectures --strict --deep "$bundle"
}

# Compare public signing requirements, without querying the privacy database.
# This is only an update warning. The app always checks AX trust at runtime.
spacebadges_satisfies_previous_requirement() {
  local previous="$1" candidate="$2" requirement
  requirement="$(codesign -d -r- "$previous" 2>&1 | sed -nE 's/^(# )?designated => (.*)$/\2/p')" || return 1
  [[ -n "$requirement" ]] || return 1
  codesign --verify --strict --all-architectures -R="$requirement" "$candidate" >/dev/null 2>&1
}

warn_spacebadges_signature_change() {
  local previous="$1" candidate="$2"
  [[ -d "$previous" ]] || return 0
  if ! spacebadges_satisfies_previous_requirement "$previous" "$candidate"; then
    echo '更新前の署名条件との一致を確認できません。アクセシビリティの再許可が必要になる場合があります。' >&2
    echo '更新後に設定でオンでも許可待ちが続く場合は、SpaceBadges →「オンでも未許可のとき」を開いてください。' >&2
  fi
}
