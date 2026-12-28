#!/bin/bash
# Downloads LCModHub (Steam login and Workshop downloads) from its author at a fixed commit.
# It has no licence, so its code is not part of this repository.
set -euo pipefail
cd "$(dirname "$0")/.."
COMMIT=a646acf500d433171d5fea3fa8da2a21e91dfcb3
DEST="${1:-Vendor/LCModHub}"
[[ -f "$DEST/Sources/LCMHSteamWorkshopClient.m" ]] && exit 0
if [[ -e "$DEST" ]]; then echo "$DEST exists but is incomplete. Move it away and try again." >&2; exit 1; fi
echo "Downloading LCModHub ${COMMIT:0:7}…"
mkdir -p "$(dirname "$DEST")"
TMP="$(mktemp -d "$(dirname "$DEST")/.lcmodhub.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
git -C "$TMP" init -q
git -C "$TMP" fetch -q --depth 1 https://github.com/123huaiyy/LCModHub.git "$COMMIT"
git -C "$TMP" checkout -q FETCH_HEAD
mv "$TMP" "$DEST"
