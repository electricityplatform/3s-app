package __PACKAGE__;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.WindowManager;
import android.widget.FrameLayout;

// شاشة الرنة والموبايل مضلم أو مقفول
public class RingActivity extends Activity {
    private static RingActivity shown;

    static void close() {
        if (shown != null) { shown.finish(); shown = null; }
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true);
            setTurnScreenOn(true);
        }
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                | WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED
                | WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON);
        RingService s = RingService.running;
        if (s == null || s.current == null) { finish(); return; }
        shown = this;
        FrameLayout root = new FrameLayout(this);
        root.setPadding(0, Math.round(40 * getResources().getDisplayMetrics().density), 0, 0);
        root.addView(s.buildCard(s.current), new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));
        setContentView(root);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        int k = e.getKeyCode();
        if (k != KeyEvent.KEYCODE_VOLUME_UP && k != KeyEvent.KEYCODE_VOLUME_DOWN
                && k != KeyEvent.KEYCODE_VOLUME_MUTE) return super.dispatchKeyEvent(e);
        RingService s = RingService.running;
        if (s != null) s.hush();
        return true;
    }

    @Override
    protected void onDestroy() {
        if (shown == this) shown = null;
        super.onDestroy();
    }
}
