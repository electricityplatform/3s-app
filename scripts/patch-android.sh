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

# 2) من الكود: MainActivity بتقرا لون خلفية الصفحة الحقيقي (بتتغير مع زرار الشمس/القمر في الموقع)
#    وبتلوّن بيه شريط الحالة وشريط التنقل، وبتظبط الأيقونات: بيضا على الغامق وسودا على الفاتح.
#    حجم الخط بيفضل بيتكيف مع إعدادات التليفون زي الأصل.
MA=$(find android/app/src/main/java -name MainActivity.java | head -n1)
PKG=$(grep -m1 '^package ' "$MA" | sed 's/^package \(.*\);.*/\1/')
cat > "$MA" <<JAVA
package ${PKG};

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.webkit.ValueCallback;
import android.webkit.WebView;
import android.widget.FrameLayout;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    // لون الشريطين: بيتحمّل من آخر لون اتحفظ، وبيتحدّث من الصفحة
    private int barColor = 0xFF070A08;
    // بنعيد تلوين الشريطين بالقوة بعد الرجوع للتطبيق
    private boolean force = true;
    // true = الخلفية فاتحة = أيقونات سودا | false = الخلفية غامقة = أيقونات بيضا
    private boolean lightBars = false;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private View topBar;
    private View bottomBar;

    // JavaScript بيرجّع لون خلفية الصفحة الحالي (جسم الصفحة، وبعدين الجذر، وبعدين أول عنصر تحت الشريط)
    private static final String READ_BG =
        "(function(){"
        + "function col(e){if(!e)return null;var s=getComputedStyle(e).backgroundColor;if(!s)return null;"
        + "var p=s.replace('rgba(','').replace('rgb(','').replace(')','').split(',');"
        + "if(p.length<3)return null;var a=p.length>3?parseFloat(p[3]):1;if(!(a>=0.5))return null;"
        + "var r=parseInt(p[0]),g=parseInt(p[1]),b=parseInt(p[2]);if(isNaN(r)||isNaN(g)||isNaN(b))return null;"
        + "return [r,g,b];}"
        + "var r=col(document.body)||col(document.documentElement);"
        + "if(!r){var e=document.elementFromPoint(Math.floor(window.innerWidth/2),2);while(e&&!r){r=col(e);e=e.parentElement;}}"
        + "if(!r&&document.readyState==='complete'){r=window.matchMedia('(prefers-color-scheme: dark)').matches?[7,10,8]:[255,255,255];}"
        + "return r?r.join(','):'';"
        + "})()";

    private final Runnable guard = new Runnable() {
        @Override
        public void run() {
            syncThemeFromPage();
            applyBars();
            updateBars();
            handler.postDelayed(this, 300);
        }
    };

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        SharedPreferences sp = getSharedPreferences("bars", Context.MODE_PRIVATE);
        boolean night = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        barColor = sp.getInt("color", night ? 0xFF070A08 : 0xFFFFFFFF);
        lightBars = isLight(barColor);
        getWindow().getDecorView().setBackgroundColor(barColor);
        addBars();
        applyBars();
    }

    @Override
    public void onResume() {
        super.onResume();
        force = true;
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
            updateBars();
        }
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        applyBars();
        updateBars();
    }

    // بيقرا لون الصفحة ويحدّث الشريطين والأيقونات
    private void syncThemeFromPage() {
        try {
            WebView wv = getBridge().getWebView();
            if (wv == null) return;
            wv.evaluateJavascript(READ_BG, new ValueCallback<String>() {
                @Override
                public void onReceiveValue(String value) {
                    try {
                        if (value == null) return;
                        String[] p = value.replace("\"", "").trim().split(",");
                        if (p.length < 3) return;
                        int r = Integer.parseInt(p[0].trim());
                        int g = Integer.parseInt(p[1].trim());
                        int b = Integer.parseInt(p[2].trim());
                        setBarColor(Color.rgb(r, g, b));
                    } catch (Exception ignored) {
                    }
                }
            });
        } catch (Exception ignored) {
        }
    }

    private boolean isLight(int color) {
        double lum = 0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color);
        return lum > 140;
    }

    private void setBarColor(int color) {
        boolean changed = color != barColor;
        if (!changed && !force) return;
        force = false;
        barColor = color;
        lightBars = isLight(color);
        if (topBar != null) topBar.setBackgroundColor(color);
        if (bottomBar != null) bottomBar.setBackgroundColor(color);
        getWindow().getDecorView().setBackgroundColor(color);
        if (changed) {
            getSharedPreferences("bars", Context.MODE_PRIVATE).edit().putInt("color", color).apply();
        }
        applyBars();
    }

    // شريطين (فوق وتحت) فوق الصفحة، ارتفاعهم بيتظبط على حجم شريط الحالة وشريط التنقل
    private void addBars() {
        try {
            FrameLayout content = (FrameLayout) findViewById(android.R.id.content);
            topBar = new View(this);
            topBar.setBackgroundColor(barColor);
            content.addView(topBar, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, Gravity.TOP));
            bottomBar = new View(this);
            bottomBar.setBackgroundColor(barColor);
            content.addView(bottomBar, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, Gravity.BOTTOM));
        } catch (Exception ignored) {
        }
    }

    private void updateBars() {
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

    // الأيقونات: سودا لو الخلفية فاتحة، بيضا لو غامقة (وبنرجّعها لو حاجة غيّرتها)
    private void applyBars() {
        try {
            Window w = getWindow();
            View decor = w.getDecorView();
            WindowInsetsControllerCompat c = WindowCompat.getInsetsController(w, decor);
            if (c.isAppearanceLightStatusBars() != lightBars) c.setAppearanceLightStatusBars(lightBars);
            if (c.isAppearanceLightNavigationBars() != lightBars) c.setAppearanceLightNavigationBars(lightBars);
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
