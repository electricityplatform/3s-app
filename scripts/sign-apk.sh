#!/usr/bin/env bash
# بيوقّع الـ APK. لو فيه ملف signing.keystore في الريبو بيستخدمه (مع الأسرار)،
# ولو مفيش بيعمل مفتاح جديد وبيحطه في ملف NEW-KEYSTORE عشان تحفظه.
set -euo pipefail
mkdir -p out
UNSIGNED=$(find android/app/build/outputs/apk/release -name "*.apk" | head -1)
[ -n "$UNSIGNED" ] || { echo "::error::مفيش APK اتبنى"; exit 1; }

BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
"$BT/zipalign" -p -f 4 "$UNSIGNED" out/aligned.apk

if [ -f signing.keystore ]; then
  : "${KEYSTORE_PASSWORD:?لازم تضيف السر KEYSTORE_PASSWORD}"
  : "${KEY_ALIAS:?لازم تضيف السر KEY_ALIAS}"
  KS=signing.keystore
  AL="$KEY_ALIAS"
  SP="$KEYSTORE_PASSWORD"
  KP="${KEY_PASSWORD:-$KEYSTORE_PASSWORD}"
  echo "new_keystore=false" >> "${GITHUB_OUTPUT:-/dev/null}"
else
  echo "::warning::مفيش signing.keystore: هعمل مفتاح جديد. احفظه من ملف NEW-KEYSTORE وإلا التحديثات الجاية مش هتنزل فوق النسخة دي."
  mkdir -p new-keystore
  AL="s3key"
  SP="$(openssl rand -hex 12)"
  KP="$SP"
  KS=new-keystore/signing.keystore
  keytool -genkeypair -keystore "$KS" -alias "$AL" -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass "$SP" -keypass "$KP" -dname "CN=3S, O=3S, C=EG"
  printf 'Key alias: %s\nKeystore password: %s\nKey password: %s\n' "$AL" "$SP" "$KP" > new-keystore/signing-key-info.txt
  echo "new_keystore=true" >> "${GITHUB_OUTPUT:-/dev/null}"
fi

"$BT/apksigner" sign --ks "$KS" --ks-key-alias "$AL" --ks-pass "pass:$SP" --key-pass "pass:$KP" \
  --out out/3S.apk out/aligned.apk
rm -f out/aligned.apk out/*.idsig
"$BT/apksigner" verify --print-certs out/3S.apk | tee out/cert.txt
