package __PACKAGE__;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.provider.Settings;

public final class S3Ring {
    public static void onResume(final Activity a) {
        // فتح التطبيق يوقف الرنة
        a.stopService(new Intent(a, RingService.class));
        final SharedPreferences p = a.getSharedPreferences("s3ring", Context.MODE_PRIVATE);
        if (p.getBoolean("asked", false) || Settings.canDrawOverlays(a)) return;
        p.edit().putBoolean("asked", true).apply();
        new AlertDialog.Builder(a)
            .setTitle("رنة الطلبات المهمة")
            .setMessage("عشان شاشة الطلب تظهر فوق وإنت بتستخدم أي تطبيق، فعّل إذن «الظهور فوق التطبيقات» لتطبيق 3S.")
            .setPositiveButton("فعّل", (dialog, w) -> {
                try {
                    a.startActivity(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:" + a.getPackageName())));
                } catch (Exception ignored) {
                }
            })
            .setNegativeButton("بعدين", null)
            .show();
    }
}
