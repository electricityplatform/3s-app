#!/usr/bin/env bash
# بيظبط رقم النسخة في مشروع أندرويد اللي اتعمل أوتوماتيك.
# الرقم بيزيد مع كل بناء عشان التحديث ينزل فوق النسخة القديمة (لازم يكون أكبر من القديم).
set -euo pipefail
VC=$((100 + ${GITHUB_RUN_NUMBER:-1}))
F=android/app/build.gradle
sed -i "s/versionCode [0-9][0-9]*/versionCode ${VC}/; s/versionName \"[^\"]*\"/versionName \"1.0.${VC}\"/" "$F"
grep -n "versionCode\|versionName" "$F"
M=android/app/src/main/AndroidManifest.xml
grep -q "RECORD_AUDIO" "$M" || sed -i 's#</manifest>#    <uses-permission android:name="android.permission.RECORD_AUDIO" />\n</manifest>#' "$M"
grep -q "android.speech.RecognitionService" "$M" || sed -i 's#</manifest>#    <queries>\n        <intent>\n            <action android:name="android.speech.RecognitionService" />\n        </intent>\n    </queries>\n</manifest>#' "$M"
grep -n "RECORD_AUDIO\|RecognitionService" "$M" || true

# لون الخلفية اللي ورا شريط الساعة والبطارية: ثابت #070A08 (نفس خلفية التطبيق) بدل ما كان بيتغيّر مع ثيم التليفون
S=android/app/src/main/res/values/styles.xml
grep -q "android:windowBackground" "$S" || sed -i 's#<item name="android:background">@null</item>#&\n        <item name="android:windowBackground">\#FF070A08</item>#' "$S"
grep -n "windowBackground" "$S" || true
