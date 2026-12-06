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

# 2) من الكود: MainActivity بترسم شريطين أسودين فوق الصفحة بالظبط ورا شريط الحالة وشريط التنقل،
#    عشان التليفون (سامسونج/شاومي/أوبو...) بيقرأ لون اللي ورا الأيقونات وبيقلبها غامقة لو لقاه أبيض
#    (وده اللي بيحصل في الثيم الفاتح). كمان بتفرض الأيقونات البيضا وتراقبها.
#    حجم الخط بيفضل بيتكيف مع إعدادات التليفون زي الأصل.
MA=$(find android/app/src/main/java -name MainActivity.java | head -n1)
PKG=$(grep -m1 '^package ' "$MA" | sed 's/^package \(.*\);.*/\1/')
cat > "$MA" <<JAVA
package ${PKG};

import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.FrameLayout;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    private static final int BAR_COLOR = 0xFF070A08;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private View topBar;
    private View bottomBar;

    private final Runnable guard = new Runnable() {
        @Override
        public void run() {
            applyBars();
            updateBlackBars();
            handler.postDelayed(this, 200);
        }
    };

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().getDecorView().setBackgroundColor(BAR_COLOR);
        addBlackBars();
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
        if (hasFocus) {
            applyBars();
            updateBlackBars();
        }
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        applyBars();
        updateBlackBars();
    }

    // شريطين أسودين (فوق وتحت) فوق الصفحة، ارتفاعهم بيتظبط على حجم شريط الحالة وشريط التنقل
    private void addBlackBars() {
        try {
            FrameLayout content = (FrameLayout) findViewById(android.R.id.content);
            topBar = new View(this);
            topBar.setBackgroundColor(BAR_COLOR);
            content.addView(topBar, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, Gravity.TOP));
            bottomBar = new View(this);
            bottomBar.setBackgroundColor(BAR_COLOR);
            content.addView(bottomBar, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, Gravity.BOTTOM));
        } catch (Exception ignored) {
        }
    }

    private void updateBlackBars() {
        try {
            if (topBar == null || bottomBar == null) return;
            View decor = getWindow().getDecorView();
            WindowInsetsCompat wi = ViewCompat.getRootWindowInsets(decor);
            if (wi == null) return;
            Insets b = wi.getInsets(WindowInsetsCompat.Type.systemBars());
            View content = findViewById(android.R.id.content);
            int[] loc = new int[2];
            content.getLocationInWindow(loc);
            // لو الصفحة أصلًا بتبدأ تحت الشريط مفيش داعي نغطي حاجة
            int top = Math.max(0, b.top - loc[1]);
            int bottomGap = decor.getHeight() - (loc[1] + content.getHeight());
            int bottom = Math.max(0, b.bottom - bottomGap);
            setBarHeight(topBar, top);
            setBarHeight(bottomBar, bottom);
        } catch (Exception ignored) {
        }
    }

    private void setBarHeight(View v, int h) {
        ViewGroup.LayoutParams lp = v.getLayoutParams();
        if (lp.height != h) {
            lp.height = h;
            v.setLayoutParams(lp);
        }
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
