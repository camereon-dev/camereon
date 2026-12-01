#!/usr/bin/env bash
# リリース APK に、写真を外へ送れる権限（通信・録音）が入っていないか確かめる。
set -euo pipefail

apk="${1:?usage: check-apk-permissions.sh <apk>}"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
aapt2="$(ls -d "$sdk"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1 || true)"
if [[ -z "$aapt2" ]]; then
  echo "aapt2 が見つかりません（ANDROID_HOME=$sdk）" >&2
  exit 1
fi

permissions="$("$aapt2" dump permissions "$apk")"
forbidden=(android.permission.INTERNET android.permission.ACCESS_NETWORK_STATE android.permission.RECORD_AUDIO)
found=0
for permission in "${forbidden[@]}"; do
  if grep -q "name='$permission'" <<<"$permissions"; then
    echo "リリース APK に入れてはいけない権限があります: $permission" >&2
    found=1
  fi
done
[[ "$found" == 0 ]] && echo "権限の確認: 通信・録音の権限は入っていません"
exit "$found"
