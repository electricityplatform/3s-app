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

# ---------------------------------------------------------------------------
# أيقونات شريط الحالة (الساعة/الشبكة/البطارية/الإشعارات) وشريط التنقل (رجوع/هوم):
# الخلفية دايمًا سودا، فالأيقونات لازم تبقى بيضا في وضع التليفون الفاتح والغامق.
# ---------------------------------------------------------------------------
# 1) من الثيم: أيقونات شريط الحالة فاتحة (بيضا) مش غامقة
grep -q "android:windowLightStatusBar" "$S" || sed -i 's#<item name="android:background">@null</item>#&\n        <item name="android:windowLightStatusBar">false</item>#' "$S"
grep -n "windowLightStatusBar" "$S" || true

# 2) من الكود: MainActivity.java بتتاخد من scripts/MainActivity.java.tpl (فيها تلوين الشريطين + التحميل).
#    s3-bridge.js بيتحط في assets وبيتحقن في الصفحة وقت التشغيل.
MA=$(find android/app/src/main/java -name MainActivity.java | head -n1)
PKG=$(grep -m1 '^package ' "$MA" | sed 's/^package \(.*\);.*/\1/')
sed "s/__PACKAGE__/${PKG}/" scripts/MainActivity.java.tpl > "$MA"
mkdir -p android/app/src/main/assets
cp scripts/s3-bridge.js android/app/src/main/assets/s3-bridge.js
echo "---- MainActivity.java ----"
head -n 3 "$MA"
ls -l android/app/src/main/assets/s3-bridge.js

# ---------------------------------------------------------------------------
# الإشعارات (Firebase Cloud Messaging)
# ---------------------------------------------------------------------------
# 1) ملف Firebase لازم يكون جوه android/app عشان الـ Gradle يفعّل خدمات جوجل
if [ -f google-services.json ]; then
  cp google-services.json android/app/google-services.json
  echo "google-services.json copied"
else
  echo "WARNING: google-services.json not found in repo root - push will NOT work"
fi
# 2) إذن الإشعارات (أندرويد 13+)
grep -q "POST_NOTIFICATIONS" "$M" || sed -i 's#</manifest>#    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n</manifest>#' "$M"
grep -n "POST_NOTIFICATIONS" "$M" || true
# 3) تأكيد إن قالب كابستور بيفعّل google-services (للمراجعة في اللوج)
grep -rn "google-services" android/build.gradle android/app/build.gradle || echo "NOTE: google-services plugin lines not found in gradle files"

# رنة الطلبات المهمة
bash scripts/ring/install.sh
