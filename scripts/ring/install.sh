#!/usr/bin/env bash
# تركيب رنة الطلبات في مشروع أندرويد (بيتنادى من آخر patch-android.sh)
set -euo pipefail
MA=$(find android/app/src/main/java -name MainActivity.java | head -n1)
DIR=$(dirname "$MA")
PKG=$(grep -m1 '^package ' "$MA" | sed 's/^package \(.*\);.*/\1/')
for f in RingService RingActivity S3MessagingService S3Ring; do
  sed "s/__PACKAGE__/${PKG}/" "scripts/ring/$f.java" > "$DIR/$f.java"
done
python3 scripts/ring/make_ringtone.py android/app/src/main/res/raw/s3_ring.wav

python3 - "$MA" <<'PY'
import sys
def edit(path, fn):
    s = open(path, encoding="utf-8").read()
    open(path, "w", encoding="utf-8").write(fn(s))

def activity(s):
    assert "super.onResume();" in s, "onResume not found"
    return s.replace("super.onResume();", "super.onResume();\n        S3Ring.onResume(this);", 1)

def manifest(s):
    if "S3MessagingService" in s: return s
    if "xmlns:tools" not in s:
        s = s.replace("<manifest ", '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
    services = '''    <service android:name="com.capacitorjs.plugins.pushnotifications.MessagingService" tools:node="remove" />
        <service android:name=".S3MessagingService" android:exported="false">
            <intent-filter><action android:name="com.google.firebase.MESSAGING_EVENT" /></intent-filter>
        </service>
        <service android:name=".RingService" android:exported="false" android:foregroundServiceType="shortService" />
        <activity android:name=".RingActivity" android:exported="false" android:showWhenLocked="true" android:turnScreenOn="true" android:excludeFromRecents="true" android:taskAffinity="" android:launchMode="singleInstance" android:theme="@android:style/Theme.Black.NoTitleBar" />
    </application>'''
    s = s.replace("</application>", services, 1)
    perms = "".join(f'    <uses-permission android:name="android.permission.{p}" />\n'
                    for p in ("SYSTEM_ALERT_WINDOW", "FOREGROUND_SERVICE", "VIBRATE"))
    return s.replace("</manifest>", perms + "</manifest>")

edit(sys.argv[1], activity)
edit("android/app/src/main/AndroidManifest.xml", manifest)
PY

G=android/app/build.gradle
grep -q "firebase-messaging" "$G" || printf '\ndependencies {\n    implementation "com.google.firebase:firebase-messaging:25.0.1"\n}\n' >> "$G"
echo "S3 ring installed"
