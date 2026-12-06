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

# 2) من الكود: MainActivity بتفرض الأيقونات البيضا وتفضل تراقبها وتصلّحها لو أي حاجة رجّعتها سودا
#    (حجم الخط بيفضل بيتكيف مع إعدادات التليفون زي الأصل).
MA=$(find android/app/src/main/java -name MainActivity.java | head -n1)
PKG=$(grep -m1 '^package ' "$MA" | sed 's/^package \(.*\);.*/\1/')
cat > "$MA" <<JAVA
package ${PKG};

import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.Window;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    private final Handler handler = new Handler(Looper.getMainLooper());

    // بيراقب كل 200ms: لو الأيقونات بقت غامقة (من الثيم أو البلجن أو الموقع) يرجّعها بيضا
    private final Runnable guard = new Runnable() {
        @Override
        public void run() {
            applyBars();
            handler.postDelayed(this, 200);
        }
    };

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applyBars();
    }

    @Override
    public void onResume() {
        super.onResume();
        handler.removeCallbacks(guard);
        handler.post(guard);
    }

    @Override
    public void onPause() {
        handler.removeCallbacks(guard);
        super.onPause();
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
    }

    private void applyBars() {
        try {
            Window w = getWindow();
            View decor = w.getDecorView();
            WindowInsetsControllerCompat c = WindowCompat.getInsetsController(w, decor);
            if (c.isAppearanceLightStatusBars()) c.setAppearanceLightStatusBars(false);
            if (c.isAppearanceLightNavigationBars()) c.setAppearanceLightNavigationBars(false);
            if (Build.VERSION.SDK_INT >= 29) {
                w.setNavigationBarContrastEnforced(false);
                w.setStatusBarContrastEnforced(false);
            }
        } catch (Exception ignored) {
        }
    }
}
JAVA
echo "---- MainActivity.java ----"
head -n 3 "$MA"
