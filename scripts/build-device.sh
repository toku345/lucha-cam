#!/bin/bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_dir"

identity_file="$repo_dir/.local-signing-identity"
if [[ ! -f "$identity_file" ]]; then
    echo 'READMEの手順で.local-signing-identityに開発用証明書のSHA-1を設定してください。' >&2
    exit 1
fi
identity="$(cat "$identity_file")"
if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
    echo '.local-signing-identityには証明書のSHA-1（40桁）だけを記載してください。' >&2
    exit 1
fi
identity="$(printf '%s' "$identity" | tr '[:lower:]' '[:upper:]')"
identities="$(security find-identity -v -p codesigning)"
if ! printf '%s\n' "$identities" | grep -F "$identity \"Apple Development:" > /dev/null; then
    echo '指定したApple Development証明書と秘密鍵が利用できません。キーチェーンを確認してください。' >&2
    exit 1
fi
if pgrep -x LuchadorCam > /dev/null; then
    echo 'ビルド前にLuchadorCamを終了してください。' >&2
    exit 1
fi

xcodegen generate
xcodebuild \
    -project LuchadorCam.xcodeproj \
    -scheme LuchadorCam \
    -configuration Debug \
    -destination 'platform=macOS' \
    -derivedDataPath .build-device \
    CODE_SIGN_IDENTITY="$identity" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGNING_ALLOWED=YES \
    build

app_path="$repo_dir/.build-device/Build/Products/Debug/LuchadorCam.app"
codesign --verify --strict "$app_path"
codesign -d -r- "$app_path"
printf '\n実機用ビルドが完了しました。起動: open "%s"\n' "$app_path"
