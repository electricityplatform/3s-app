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

# 2) من الكود: MainActivity بتفرض الأيقونات البيضا في كل مرة التطبيق يفتح أو الثيم/الإعدادات تتغير،
#    وبتثبّت حجم خط الصفحة على 100% عشان تكبير خط التليفون ما يبوّظش تصميم الموقع (القايمة الجانبية).
MA=$(find android/app/src/main/java -name MainActivity.java | head -n1)
PKG=$(grep -m1 '^package ' "$MA" | sed 's/^package \(.*\);.*/\1/')
cat > "$MA" <<JAVA
package ${PKG};

import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.Window;
import android.webkit.WebView;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applyBars();
        lockTextZoom();
    }

    @Override
    public void onResume() {
        super.onResume();
        applyBars();
        lockTextZoom();
        reapplyLater();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) applyBars();
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        applyBars();
        lockTextZoom();
        reapplyLater();
    }

    // أيقونات بيضا على الخلفية السودا (شريط الحالة + شريط التنقل) بغض النظر عن وضع التليفون
    private void applyBars() {
        try {
            Window w = getWindow();
            View decor = w.getDecorView();
            WindowInsetsControllerCompat c = WindowCompat.getInsetsController(w, decor);
            c.setAppearanceLightStatusBars(false);
            c.setAppearanceLightNavigationBars(false);
            if (Build.VERSION.SDK_INT >= 29) {
                w.setNavigationBarContrastEnforced(false);
                w.setStatusBarContrastEnforced(false);
            }
        } catch (Exception ignored) {
        }
    }

    // تكرار بسيط بعد نص ثانية لو حاجة تانية غيّرت اللون بعد ما فتحنا
    private void reapplyLater() {
        try {
            getWindow().getDecorView().postDelayed(new Runnable() {
                @Override
                public void run() {
                    applyBars();
                }
            }, 500);
        } catch (Exception ignored) {
        }
    }

    // حجم خط الصفحة ثابت 100% مهما كان حجم خط التليفون
    private void lockTextZoom() {
        try {
            WebView wv = getBridge().getWebView();
            if (wv != null) wv.getSettings().setTextZoom(100);
        } catch (Exception ignored) {
        }
    }
}
JAVA
echo "---- MainActivity.java ----"
head -n 3 "$MA"
