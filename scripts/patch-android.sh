#!/usr/bin/env bash
# بيظبط رقم النسخة في مشروع أندرويد اللي اتعمل أوتوماتيك.
# الرقم بيزيد مع كل بناء عشان التحديث ينزل فوق النسخة القديمة (لازم يكون أكبر من القديم).
set -euo pipefail
VC=$((100 + ${GITHUB_RUN_NUMBER:-1}))
F=android/app/build.gradle
sed -i "s/versionCode [0-9][0-9]*/versionCode ${VC}/; s/versionName \"[^\"]*\"/versionName \"1.0.${VC}\"/" "$F"
grep -n "versionCode\|versionName" "$F"
