#!/usr/bin/env bash
set -euo pipefail

TAG="${1:-}"
IPA_NAME="${2:-}"
CHANGELOG="${3:-CHANGELOG.md}"

if [[ -z "$TAG" || -z "$IPA_NAME" ]]; then
  echo "usage: release-notes.sh <tag> <ipa-name> [changelog]" >&2
  exit 1
fi

if [[ ! -f "$CHANGELOG" ]]; then
  echo "missing changelog: $CHANGELOG" >&2
  exit 1
fi

if [[ ! -f "$IPA_NAME" ]]; then
  echo "missing ipa: $IPA_NAME" >&2
  exit 1
fi

section="$(
  awk -v tag="$TAG" '
    $0 == "## " tag { found=1; next }
    found && /^## / { exit }
    found { print }
  ' "$CHANGELOG"
)"

if [[ -z "${section//[[:space:]]/}" ]]; then
  echo "CHANGELOG.md has no section for ${TAG}" >&2
  exit 1
fi

sha="$(shasum -a 256 "$IPA_NAME" | awk '{print $1}')"

printf '%s\n' "$section"
printf '\n### 安装\n\n'
printf '这是未签名 IPA。请用 LiveContainer 或 SideStore 安装，不要当作 App Store 正式包。\n'
printf '\n### SHA-256\n\n'
printf '`%s`\n\n' "$IPA_NAME"
printf '`%s`\n' "$sha"
