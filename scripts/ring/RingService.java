package __PACKAGE__;

import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ServiceInfo;
import android.content.res.AssetFileDescriptor;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.media.VolumeProvider;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.os.Build;
import android.os.CountDownTimer;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.Vibrator;
import android.provider.Settings;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import androidx.core.app.NotificationCompat;
import java.util.Map;

public class RingService extends Service {
    private static final String LOUD = "s3_ring_v1";
    private static final String QUIET = "s3_ring_quiet_v1";
    private static final String STOP = "s3.ring.STOP";
    private static final int ID = 7301;
    private static final int GREEN = 0xFF22A559;
    private static final int BLACK = 0xFF0B0B0B;
    private static final long RING_MS = 45000;

    static volatile RingService running;
    private ProgressBar bar;
    private boolean litByUs;
    private MediaPlayer player;
    private Vibrator vibrator;
    private View card;
    private CountDownTimer timer;
    Intent current;
    private MediaSession session;
    private BroadcastReceiver volumeReceiver;

    // حد تاني رد على الطلب
    static void stopFor(final Context c, final String notifId) {
        new Handler(Looper.getMainLooper()).post(() -> {
            if (notifId == null) return;
            Intent d = new Intent().putExtra("notif_id", notifId);
            RingService s = running;
            if (s != null && s.current != null && notifId.equals(s.current.getStringExtra("notif_id"))) {
                s.current = null;
                s.stopSelf();
            }
            c.getSystemService(NotificationManager.class).cancel(idOf(d));
        });
    }

    // «سيبه مفتوح»: مايرنش تاني على الموبايل ده
    private static void dismiss(Context c, Intent d) {
        String id = d.getStringExtra("notif_id");
        if (id != null) c.getSharedPreferences("s3ring", MODE_PRIVATE).edit().putBoolean("no_" + id, true).apply();
    }

    static void start(Context c, Map<String, String> d) {
        if (c.getSharedPreferences("s3ring", MODE_PRIVATE).getBoolean("no_" + d.get("notif_id"), false)) return;
        Intent i = new Intent(c, RingService.class);
        for (Map.Entry<String, String> e : d.entrySet()) i.putExtra(e.getKey(), e.getValue());
        long sent = 0;
        try { sent = Long.parseLong(d.get("sent_at")); } catch (Exception ignored) { }
        // رسالة وصلت متأخرة (الموبايل كان مقفول): إشعار من غير رنة
        boolean late = sent > 0 && System.currentTimeMillis() - sent > 10 * 60 * 1000;
        if (!late) {
            try {
                if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i);
                else c.startService(i);
                return;
            } catch (Exception ignored) { }
        }
        leftover(c, i);
    }

    @Override
    public IBinder onBind(Intent intent) { return null; }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null) { stopSelf(); return START_NOT_STICKY; }
        if (STOP.equals(intent.getAction())) {
            if (current != null) {
                dismiss(this, current);
                leftover(this, current);
            }
            stopSelf();
            return START_NOT_STICKY;
        }
        if (current != null) leftover(this, current); // طلب جديد وفيه رنة شغالة
        silence();
        running = this;
        current = intent;
        channels(this);

        boolean overlay = canOverlay();
        Notification n = build(this, intent, overlay ? QUIET : LOUD, true);
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE);
            else startForeground(ID, n);
        } catch (Exception e) {
            leftover(this, intent);
            stopSelf();
            return START_NOT_STICKY;
        }
        ring();
        listenVolumeKeys();
        bar = null;
        litByUs = false;
        if (overlay) show(intent);
        else if (Build.VERSION.SDK_INT >= 26 && Settings.canDrawOverlays(this)) {
            // الشاشة مضلمة أو مقفولة: ننوّر شاشة الرنة عشان زراير الصوت توصلها
            try {
                startActivity(new Intent(this, RingActivity.class)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_USER_ACTION));
                litByUs = true;
            } catch (Exception ignored) { }
        }
        timer = new CountDownTimer(RING_MS, 250) {
            @Override public void onTick(long left) { if (bar != null) bar.setProgress((int) left); }
            @Override public void onFinish() {
                leftover(RingService.this, current);
                stopSelf();
            }
        }.start();
        return START_NOT_STICKY;
    }

    @Override
    public void onTimeout(int startId) { stopSelf(); }

    @Override
    public void onDestroy() {
        running = null;
        silence();
        super.onDestroy();
    }

    private boolean canOverlay() {
        if (Build.VERSION.SDK_INT < 26 || !Settings.canDrawOverlays(this)) return false;
        KeyguardManager k = (KeyguardManager) getSystemService(KEYGUARD_SERVICE);
        PowerManager p = (PowerManager) getSystemService(POWER_SERVICE);
        return !k.isKeyguardLocked() && p.isInteractive();
    }

    private void ring() {
        AudioManager am = (AudioManager) getSystemService(AUDIO_SERVICE);
        try {
            AssetFileDescriptor fd = getResources().openRawResourceFd(R.raw.s3_ring);
            player = new MediaPlayer();
            player.setAudioAttributes(new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
            player.setDataSource(fd.getFileDescriptor(), fd.getStartOffset(), fd.getLength());
            fd.close();
            player.setLooping(true);
            player.prepare();
            player.start();
        } catch (Exception ignored) { }
        if (am.getRingerMode() != AudioManager.RINGER_MODE_SILENT) {
            vibrator = (Vibrator) getSystemService(VIBRATOR_SERVICE);
            try { vibrator.vibrate(new long[]{0, 400, 250, 400, 1400}, 0); } catch (Exception ignored) { }
        }
    }

    // زرار الصوت (علي أو وطي) بيكتم الرنة، والشاشة بتفضل لحد ما يرد
    private void listenVolumeKeys() {
        try {
            session = new MediaSession(this, "s3ring");
            session.setPlaybackState(new PlaybackState.Builder()
                    .setState(PlaybackState.STATE_PLAYING, 0, 1f).build());
            session.setPlaybackToRemote(new VolumeProvider(VolumeProvider.VOLUME_CONTROL_RELATIVE, 100, 50) {
                @Override public void onAdjustVolume(int direction) { if (direction != 0) hush(); }
            });
            session.setActive(true);
        } catch (Exception ignored) { }
        // احتياطي للموبايلات اللي بتغير الصوت على طول
        // وكمان زرار الباور: دوسة واحدة تكتم
        final long startedAt = android.os.SystemClock.elapsedRealtime();
        final boolean startedOn = ((PowerManager) getSystemService(POWER_SERVICE)).isInteractive();
        try {
            volumeReceiver = new BroadcastReceiver() {
                @Override public void onReceive(Context c, Intent i) {
                    String a = i.getAction();
                    // الإشعار نفسه ممكن ينوّر الشاشة ويطفيها، فمانعتبرش ده دوسة
                    if (Intent.ACTION_SCREEN_ON.equals(a)
                            && android.os.SystemClock.elapsedRealtime() - startedAt < 2000) return;
                    if (Intent.ACTION_SCREEN_OFF.equals(a) && !startedOn && !litByUs) return;
                    hush();
                }
            };
            IntentFilter f = new IntentFilter("android.media.VOLUME_CHANGED_ACTION");
            f.addAction(Intent.ACTION_SCREEN_ON);
            f.addAction(Intent.ACTION_SCREEN_OFF);
            if (Build.VERSION.SDK_INT >= 33) registerReceiver(volumeReceiver, f, Context.RECEIVER_EXPORTED);
            else registerReceiver(volumeReceiver, f);
        } catch (Exception ignored) { }
    }

    void hush() {
        if (player != null) { try { player.release(); } catch (Exception ignored) { } player = null; }
        if (vibrator != null) { vibrator.cancel(); vibrator = null; }
        if (session != null) { try { session.release(); } catch (Exception ignored) { } session = null; }
        if (volumeReceiver != null) { try { unregisterReceiver(volumeReceiver); } catch (Exception ignored) { } volumeReceiver = null; }
    }

    private void silence() {
        hush();
        RingActivity.close();
        if (timer != null) { timer.cancel(); timer = null; }
        if (card != null) {
            try { ((WindowManager) getSystemService(WINDOW_SERVICE)).removeView(card); } catch (Exception ignored) { }
            card = null;
        }
    }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }

    private static String text(Intent i, String key, String def) {
        String s = i.getStringExtra(key);
        return s == null || s.isEmpty() ? def : s;
    }

    private GradientDrawable shape(int fill, int stroke, int radius) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(fill);
        g.setCornerRadius(dp(radius));
        if (stroke != 0) g.setStroke(dp(2), stroke);
        return g;
    }

    private TextView label(String s, int size, int color, boolean bold) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(size);
        t.setTextColor(color);
        if (bold) t.setTypeface(Typeface.DEFAULT_BOLD);
        return t;
    }

    private TextView button(String s, int fill, int stroke) {
        TextView b = label(s, 15, Color.WHITE, true);
        b.setGravity(Gravity.CENTER);
        b.setPadding(dp(8), dp(12), dp(8), dp(12));
        b.setBackground(shape(fill, stroke, 12));
        return b;
    }

    private void show(Intent i) {
        LinearLayout wrap = buildCard(i);
        WindowManager.LayoutParams lp = new WindowManager.LayoutParams(-1, -2,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL, PixelFormat.TRANSLUCENT);
        lp.gravity = Gravity.TOP;
        try {
            ((WindowManager) getSystemService(WINDOW_SERVICE)).addView(wrap, lp);
            card = wrap;
            wrap.requestFocus();
        } catch (Exception ignored) { }
    }

    LinearLayout buildCard(final Intent i) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);
        box.setPadding(dp(16), dp(14), dp(16), dp(14));
        box.setBackground(shape(BLACK, GREEN, 20));

        LinearLayout head = new LinearLayout(this);
        head.setGravity(Gravity.CENTER_VERTICAL);
        TextView badge = label("3S", 14, Color.WHITE, true);
        badge.setPadding(dp(9), dp(4), dp(9), dp(4));
        badge.setBackground(shape(GREEN, 0, 8));
        TextView title = label(text(i, "title", "طلب جديد"), 17, Color.WHITE, true);
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
        tp.setMarginStart(dp(10));
        head.addView(badge);
        head.addView(title, tp);
        box.addView(head);

        TextView sum = label(text(i, "summary", text(i, "body", "")), 14, 0xFFE4E4E4, false);
        sum.setMaxLines(6);
        sum.setLineSpacing(0, 1.2f);
        sum.setPadding(0, dp(10), 0, dp(12));
        box.addView(sum);

        bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        bar.setMax((int) RING_MS);
        bar.setProgress((int) RING_MS);
        bar.setProgressTintList(android.content.res.ColorStateList.valueOf(GREEN));
        box.addView(bar, new LinearLayout.LayoutParams(-1, dp(6)));

        LinearLayout row = new LinearLayout(this);
        row.setPadding(0, dp(12), 0, 0);
        TextView open = button("عرض الطلب", GREEN, 0);
        TextView later = button("سيبه مفتوح", BLACK, Color.WHITE);
        LinearLayout.LayoutParams a = new LinearLayout.LayoutParams(0, -2, 1);
        LinearLayout.LayoutParams b = new LinearLayout.LayoutParams(0, -2, 1);
        b.setMarginStart(dp(10));
        row.addView(open, a);
        row.addView(later, b);
        box.addView(row);

        open.setOnClickListener(v -> {
            try { startActivity(openIntent(this, i)); } catch (Exception ignored) { }
            stopSelf();
        });
        later.setOnClickListener(v -> {
            dismiss(this, i);
            leftover(this, i);
            stopSelf();
        });

        // الشاشة نفسها بتستقبل زراير الصوت
        LinearLayout wrap = new LinearLayout(this) {
            @Override public boolean dispatchKeyEvent(KeyEvent e) {
                int k = e.getKeyCode();
                if (k != KeyEvent.KEYCODE_VOLUME_UP && k != KeyEvent.KEYCODE_VOLUME_DOWN
                        && k != KeyEvent.KEYCODE_VOLUME_MUTE) return super.dispatchKeyEvent(e);
                if (e.getAction() == KeyEvent.ACTION_DOWN) hush();
                else {
                    // بعد الكتم نرجّع الزراير والكيبورد للتطبيق اللي تحت
                    WindowManager.LayoutParams p = (WindowManager.LayoutParams) getLayoutParams();
                    p.flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
                    try { ((WindowManager) getSystemService(WINDOW_SERVICE)).updateViewLayout(this, p); }
                    catch (Exception ignored) { }
                }
                return true;
            }
        };
        wrap.setFocusable(true);
        wrap.setFocusableInTouchMode(true);
        wrap.setPadding(dp(10), dp(6), dp(10), 0);
        wrap.addView(box, new LinearLayout.LayoutParams(-1, -2));

        return wrap;
    }

    private static void channels(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager m = c.getSystemService(NotificationManager.class);
        NotificationChannel loud = new NotificationChannel(LOUD, "طلبات مهمة", NotificationManager.IMPORTANCE_HIGH);
        loud.setSound(null, null);
        loud.enableVibration(false);
        m.createNotificationChannel(loud);
        NotificationChannel quiet = new NotificationChannel(QUIET, "طلبات مستنية رد", NotificationManager.IMPORTANCE_LOW);
        m.createNotificationChannel(quiet);
    }

    private static Intent openIntent(Context c, Intent d) {
        Intent i = new Intent(c, MainActivity.class);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        // نفس شكل ضغطة الإشعار العادي، فالموقع يفتح الطلب على طول
        i.putExtra("google.message_id", "s3ring-" + System.currentTimeMillis());
        i.putExtra("kind", text(d, "kind", ""));
        i.putExtra("order_type", text(d, "order_type", ""));
        i.putExtra("order_id", text(d, "order_id", ""));
        return i;
    }

    private static int idOf(Intent d) {
        try { return 10000 + (int) (Long.parseLong(d.getStringExtra("notif_id")) % 100000); }
        catch (Exception e) { return 9999; }
    }

    private static Notification build(Context c, Intent d, String channel, boolean ringing) {
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        PendingIntent open = PendingIntent.getActivity(c, idOf(d), openIntent(c, d), flags);
        String body = text(d, "summary", text(d, "body", ""));
        NotificationCompat.Builder b = new NotificationCompat.Builder(c, channel)
                .setSmallIcon(c.getApplicationInfo().icon)
                .setColor(GREEN)
                .setContentTitle(text(d, "title", "3S"))
                .setContentText(body)
                .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(open)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true);
        if (ringing) {
            PendingIntent stop = PendingIntent.getService(c, 1,
                    new Intent(c, RingService.class).setAction(STOP), flags);
            b.setOngoing(true)
             .setCategory(NotificationCompat.CATEGORY_CALL)
             .addAction(0, "عرض الطلب", open)
             .addAction(0, "سيبه مفتوح", stop);
        }
        return b.build();
    }

    // إشعار صامت يفضل موجود بعد ما الرنة تقف
    private static void leftover(Context c, Intent d) {
        if (d == null) return;
        channels(c);
        try {
            c.getSystemService(NotificationManager.class).notify(idOf(d), build(c, d, QUIET, false));
        } catch (Exception ignored) { }
    }
}
