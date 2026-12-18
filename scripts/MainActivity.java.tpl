package __PACKAGE__;

import android.app.DownloadManager;
import android.content.BroadcastReceiver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Rect;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.Gravity;
import android.view.PixelCopy;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.webkit.CookieManager;
import android.webkit.DownloadListener;
import android.webkit.JavascriptInterface;
import android.webkit.MimeTypeMap;
import android.webkit.URLUtil;
import android.webkit.ValueCallback;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.HashSet;
import java.util.Set;

public class MainActivity extends BridgeActivity {

    private static final int DARK_BAR = 0xFF070A08;
    private static final int LIGHT_BAR = 0xFFFFFFFF;

    // ---------------- الشريطين (الحالة + التنقل) ----------------
    private int barColor = DARK_BAR;
    private boolean force = true;
    // true = الخلفية فاتحة = أيقونات سودا | false = الخلفية غامقة = أيقونات بيضا
    private boolean lightBars = false;
    // الوضع اللي اتحدد للصفحة (بعد التأكد)
    private boolean pageLight = false;
    private boolean pendingLight = false;
    private int pendingCount = 0;
    private Integer cssColor = null;
    private long cssAt = 0;
    private Boolean themeDark = null;
    private long themeAt = 0;
    private Integer pixColor = null;
    private long pixAt = 0;
    private boolean pixBusy = false;
    private int tick = 0;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private View topBar;
    private View bottomBar;

    // ---------------- التحميل ----------------
    private boolean downloadsReady = false;
    private String bridgeJs = "";
    private final Object dlLock = new Object();
    private ByteArrayOutputStream dlBuf = null;
    private String dlName = "";
    private String dlMime = "";
    private WebView printView = null;
    private boolean ifaceChecked = false;
    private boolean helloShown = false;
    private final Set<Long> myDownloads = new HashSet<Long>();

    private final BroadcastReceiver doneReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context ctx, Intent intent) {
            try {
                long id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L);
                boolean mine;
                synchronized (myDownloads) {
                    mine = myDownloads.remove(Long.valueOf(id));
                }
                if (!mine) return;
                DownloadManager dm = (DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE);
                Uri u = dm.getUriForDownloadedFile(id);
                String m = dm.getMimeTypeForDownloadedFile(id);
                if (u != null) {
                    toast("تم التحميل");
                    openFile(u, m);
                } else {
                    toast("فشل التحميل");
                }
            } catch (Exception ignored) {
            }
        }
    };

    private final Runnable guard = new Runnable() {
        @Override
        public void run() {
            tick++;
            ensureDownloads();
            injectBridge();
            checkInterface();
            decide();
            syncThemeSignal();
            syncThemeFromPage();
            samplePixels();
            applyBars();
            updateBars();
            handler.postDelayed(this, 300);
        }
    };

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        SharedPreferences sp = getSharedPreferences("bars2", Context.MODE_PRIVATE);
        boolean night = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        lightBars = sp.getBoolean("light", !night);
        pageLight = lightBars;
        barColor = sp.getInt("color", lightBars ? LIGHT_BAR : DARK_BAR);
        // لون الأيقونات لازم يطابق لون الشريط المحفوظ (شريط غامق = أيقونات بيضا، شريط فاتح = أيقونات سودا)
        lightBars = classify(barColor, lightBars);
        pageLight = lightBars;
        getWindow().getDecorView().setBackgroundColor(barColor);
        addBars();
        applyBars();
        try {
            ContextCompat.registerReceiver(this, doneReceiver,
                new IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE),
                ContextCompat.RECEIVER_EXPORTED);
        } catch (Exception ignored) {
        }
        ensureDownloads();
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
    public void onDestroy() {
        try {
            unregisterReceiver(doneReceiver);
        } catch (Exception ignored) {
        }
        super.onDestroy();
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

    // =====================================================================
    // التحميل
    // =====================================================================

    private void ensureDownloads() {
        if (downloadsReady) return;
        try {
            if (getBridge() == null) return;
            WebView wv = getBridge().getWebView();
            if (wv == null) return;
            wv.setBackgroundColor(barColor);
            bridgeJs = readAsset("s3-bridge.js");
            wv.addJavascriptInterface(new S3Bridge(), "S3Android");
            wv.setDownloadListener(new DownloadListener() {
                @Override
                public void onDownloadStart(String url, String userAgent, String contentDisposition, String mimetype, long contentLength) {
                    handleDownload(url, userAgent, contentDisposition, mimetype);
                }
            });
            downloadsReady = true;
        } catch (Exception ignored) {
        }
    }

    // لو الصفحة مش شايفة S3Android (اتضافت بعد بداية التحميل) نعيد تحميلها مرة واحدة
    private void checkInterface() {
        try {
            if (ifaceChecked || !downloadsReady || tick < 8) return;
            final WebView wv = getBridge().getWebView();
            if (wv == null || wv.getProgress() < 100) return;
            wv.evaluateJavascript("typeof window.S3Android", new ValueCallback<String>() {
                @Override
                public void onReceiveValue(String value) {
                    try {
                        if (ifaceChecked) return;
                        ifaceChecked = true;
                        if (value != null && value.contains("undefined")) {
                            wv.reload();
                        }
                    } catch (Exception ignored) {
                    }
                }
            });
        } catch (Exception ignored) {
        }
    }

    private void injectBridge() {
        try {
            if (!downloadsReady || bridgeJs.length() == 0) return;
            WebView wv = getBridge().getWebView();
            if (wv != null) wv.evaluateJavascript(bridgeJs, null);
        } catch (Exception ignored) {
        }
    }

    private String readAsset(String name) {
        try {
            InputStream in = getAssets().open(name);
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            byte[] b = new byte[4096];
            int r;
            while ((r = in.read(b)) > 0) {
                o.write(b, 0, r);
            }
            in.close();
            return o.toString("UTF-8");
        } catch (Exception e) {
            return "";
        }
    }

    // جاي من DownloadListener (الصفحة نفسها رجّعت ملف)
    private void handleDownload(String url, String ua, String cd, String mime) {
        try {
            if (url == null) return;
            if (url.startsWith("blob:")) {
                WebView wv = getBridge().getWebView();
                String q = url.replace("\\", "\\\\").replace("'", "\\'");
                wv.evaluateJavascript("window.__s3save && window.__s3save('" + q + "')", null);
                return;
            }
            if (url.startsWith("data:")) {
                saveDataUrl(url);
                return;
            }
            if (url.startsWith("http")) {
                enqueueDownload(url, ua, cd, mime, "");
            }
        } catch (Exception e) {
            toast("تعذر بدء التحميل");
        }
    }

    private void saveDataUrl(String url) {
        try {
            int comma = url.indexOf(',');
            if (comma < 0) return;
            String head = url.substring(5, comma);
            String body = url.substring(comma + 1);
            String mime = head.split(";")[0];
            byte[] data;
            if (head.contains(";base64")) {
                data = Base64.decode(body, Base64.DEFAULT);
            } else {
                data = Uri.decode(body).getBytes("UTF-8");
            }
            saveBytes(data, "", mime);
        } catch (Exception e) {
            toast("تعذر حفظ الملف");
        }
    }

    private void enqueueDownload(String url, String ua, String cd, String mime, String name) {
        try {
            String fileName = (name != null && name.length() > 0) ? name : URLUtil.guessFileName(url, cd, mime);
            DownloadManager.Request r = new DownloadManager.Request(Uri.parse(url));
            if (mime != null && mime.length() > 0) r.setMimeType(mime);
            String cookie = CookieManager.getInstance().getCookie(url);
            if (cookie != null) r.addRequestHeader("Cookie", cookie);
            if (ua != null) r.addRequestHeader("User-Agent", ua);
            r.setTitle(fileName);
            r.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
            if (Build.VERSION.SDK_INT >= 29) {
                r.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, fileName);
            } else {
                r.setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, fileName);
            }
            DownloadManager dm = (DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE);
            long id = dm.enqueue(r);
            synchronized (myDownloads) {
                myDownloads.add(Long.valueOf(id));
            }
            toast("بدأ التحميل...");
        } catch (Exception e) {
            // لو DownloadManager فشل، نفتح الرابط في المتصفح
            try {
                Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                startActivity(i);
            } catch (Exception ignored) {
                toast("تعذر التحميل");
            }
        }
    }

    private String cleanName(String name, String mime) {
        String n = (name == null) ? "" : name.trim();
        n = n.replaceAll("[\\\\/:*?\"<>|]", "_");
        String ext = null;
        if (mime != null && mime.length() > 0) {
            ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime);
        }
        if (n.length() == 0) {
            n = "3S-" + System.currentTimeMillis();
        }
        if (n.indexOf('.') < 0 && ext != null) {
            n = n + "." + ext;
        }
        return n;
    }

    // بيحفظ الملف في التحميلات وبيفتحه
    private void saveBytes(byte[] data, String name, String mimeIn) {
        try {
            String mime = (mimeIn == null || mimeIn.length() == 0) ? "application/octet-stream" : mimeIn;
            String fileName = cleanName(name, mime);
            Uri uri;
            if (Build.VERSION.SDK_INT >= 29) {
                ContentValues v = new ContentValues();
                v.put(MediaStore.MediaColumns.DISPLAY_NAME, fileName);
                v.put(MediaStore.MediaColumns.MIME_TYPE, mime);
                v.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
                uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
                if (uri == null) throw new Exception("insert failed");
                OutputStream os = getContentResolver().openOutputStream(uri);
                os.write(data);
                os.close();
            } else {
                File dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
                dir.mkdirs();
                File f = new File(dir, fileName);
                FileOutputStream os = new FileOutputStream(f);
                os.write(data);
                os.close();
                uri = FileProvider.getUriForFile(this, getPackageName() + ".fileprovider", f);
            }
            toast("اتحفظ في التحميلات: " + fileName);
            openFile(uri, mime);
        } catch (Exception e) {
            toast("تعذر حفظ الملف");
        }
    }

    private void openFile(final Uri uri, final String mime) {
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                try {
                    Intent i = new Intent(Intent.ACTION_VIEW);
                    i.setDataAndType(uri, (mime == null || mime.length() == 0) ? "*/*" : mime);
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
                    startActivity(i);
                } catch (Exception e) {
                    toast("الملف في مجلد التحميلات");
                }
            }
        });
    }

    private void toast(final String msg) {
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                try {
                    Toast.makeText(MainActivity.this, msg, Toast.LENGTH_LONG).show();
                } catch (Exception ignored) {
                }
            }
        });
    }

    // الدوال اللي الصفحة بتناديها (عن طريق s3-bridge.js)
    private class S3Bridge {
        @JavascriptInterface
        public void saveBegin(String name, String mime) {
            synchronized (dlLock) {
                dlBuf = new ByteArrayOutputStream();
                dlName = name == null ? "" : name;
                dlMime = mime == null ? "" : mime;
            }
        }

        @JavascriptInterface
        public void saveChunk(String b64) {
            try {
                byte[] part = Base64.decode(b64, Base64.DEFAULT);
                synchronized (dlLock) {
                    if (dlBuf != null) dlBuf.write(part, 0, part.length);
                }
            } catch (Exception ignored) {
            }
        }

        @JavascriptInterface
        public void saveEnd() {
            byte[] data = null;
            String n;
            String m;
            synchronized (dlLock) {
                if (dlBuf != null) data = dlBuf.toByteArray();
                n = dlName;
                m = dlMime;
                dlBuf = null;
            }
            if (data != null) saveBytes(data, n, m);
        }

        @JavascriptInterface
        public void downloadUrl(final String url, final String name) {
            if (url == null || !url.startsWith("http")) return;
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    try {
                        String ua = getBridge().getWebView().getSettings().getUserAgentString();
                        enqueueDownload(url, ua, null, null, name == null ? "" : name);
                    } catch (Exception ignored) {
                    }
                }
            });
        }

        @JavascriptInterface
        public void print() {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    try {
                        WebView wv = getBridge().getWebView();
                        PrintManager pm = (PrintManager) getSystemService(Context.PRINT_SERVICE);
                        pm.print("3S", wv.createPrintDocumentAdapter("3S"), new PrintAttributes.Builder().build());
                    } catch (Exception ignored) {
                    }
                }
            });
        }

        @JavascriptInterface
        public void printHtml(final String html, final String baseUrl) {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    try {
                        final WebView pv = new WebView(MainActivity.this);
                        pv.getSettings().setJavaScriptEnabled(true);
                        final boolean[] done = new boolean[] { false };
                        pv.setWebViewClient(new WebViewClient() {
                            @Override
                            public void onPageFinished(WebView v, String u) {
                                if (done[0]) return;
                                done[0] = true;
                                try {
                                    PrintManager pm = (PrintManager) getSystemService(Context.PRINT_SERVICE);
                                    pm.print("3S", v.createPrintDocumentAdapter("3S"), new PrintAttributes.Builder().build());
                                } catch (Exception ignored) {
                                }
                            }
                        });
                        printView = pv;
                        pv.loadDataWithBaseURL(baseUrl, html, "text/html", "UTF-8", null);
                    } catch (Exception ignored) {
                    }
                }
            });
        }

        @JavascriptInterface
        public void openExternal(final String url) {
            if (url == null || !url.startsWith("http")) return;
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    try {
                        Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                        startActivity(i);
                    } catch (Exception ignored) {
                    }
                }
            });
        }

        @JavascriptInterface
        public void hello() {
            if (helloShown) return;
            helloShown = true;
            MainActivity.this.toast("نظام التحميل شغّال");
        }

        @JavascriptInterface
        public void toast(String msg) {
            MainActivity.this.toast(msg);
        }
    }

    // =====================================================================
    // الشريطين (ألوان + أيقونات)
    // =====================================================================

    private static int lum(int c) {
        return (int) (0.299 * Color.red(c) + 0.587 * Color.green(c) + 0.114 * Color.blue(c));
    }

    // غامق جدًا = false، فاتح جدًا = true، وبينهم بنفضل على القرار القديم (عشان ميبقاش فيه رعشة)
    private boolean classify(int c, boolean prev) {
        int l = lum(c);
        if (l < 100) return false;
        if (l > 155) return true;
        return prev;
    }

    // بيقرر وضع الصفحة (فاتح/غامق): أولًا من علامة الموقع نفسه، وبعدين من اللي ظاهر على الشاشة
    private void decide() {
        long now = System.currentTimeMillis();
        boolean haveTheme = themeDark != null && now - themeAt < 2000;
        boolean havePix = pixColor != null && now - pixAt < 2000;
        boolean haveCss = cssColor != null && now - cssAt < 2000;
        boolean seen;
        if (haveTheme) {
            seen = !themeDark.booleanValue();
        } else {
            if (!havePix && !haveCss) return;
            // أثناء التحميل الصفحة بتبقى فاضية (بيضا)، فمنخمّنش منها
            try {
                WebView wv = getBridge().getWebView();
                if (wv != null && wv.getProgress() < 100) return;
            } catch (Exception ignored) {
            }
            int ref = havePix ? pixColor.intValue() : cssColor.intValue();
            seen = classify(ref, pageLight);
        }
        if (seen == pageLight) {
            pendingCount = 0;
        } else {
            if (pendingLight != seen) {
                pendingLight = seen;
                pendingCount = 0;
            }
            pendingCount++;
            if (pendingCount >= 2) {
                pageLight = seen;
                pendingCount = 0;
            }
        }
        int color = pageLight ? LIGHT_BAR : DARK_BAR;
        // لو لون الصفحة من CSS متوافق مع الوضع، نستخدمه عشان الشريط يطابق الصفحة بالظبط
        if (haveCss && classify(cssColor.intValue(), pageLight) == pageLight) {
            color = cssColor.intValue();
        }
        setBar(color, pageLight);
    }

    // بيقرا علامة الوضع من الصفحة
    private void syncThemeSignal() {
        try {
            WebView wv = getBridge().getWebView();
            if (wv == null) return;
            wv.evaluateJavascript("window.__s3theme ? window.__s3theme() : ''", new ValueCallback<String>() {
                @Override
                public void onReceiveValue(String value) {
                    try {
                        if (value == null) return;
                        String v = value.replace("\"", "").trim();
                        if (v.equals("dark")) {
                            themeDark = Boolean.TRUE;
                            themeAt = System.currentTimeMillis();
                        } else if (v.equals("light")) {
                            themeDark = Boolean.FALSE;
                            themeAt = System.currentTimeMillis();
                        } else {
                            themeDark = null;
                        }
                    } catch (Exception ignored) {
                    }
                }
            });
        } catch (Exception ignored) {
        }
    }

    // بيقرا لون خلفية الصفحة من CSS
    private void syncThemeFromPage() {
        try {
            WebView wv = getBridge().getWebView();
            if (wv == null) return;
            wv.evaluateJavascript("window.__s3bg ? window.__s3bg() : ''", new ValueCallback<String>() {
                @Override
                public void onReceiveValue(String value) {
                    try {
                        if (value == null) return;
                        String[] p = value.replace("\"", "").trim().split(",");
                        if (p.length < 3) {
                            cssColor = null;
                            return;
                        }
                        int r = Integer.parseInt(p[0].trim());
                        int g = Integer.parseInt(p[1].trim());
                        int b = Integer.parseInt(p[2].trim());
                        cssColor = Integer.valueOf(Color.rgb(r, g, b));
                        cssAt = System.currentTimeMillis();
                    } catch (Exception ignored) {
                    }
                }
            });
        } catch (Exception ignored) {
        }
    }

    // بياخد عينة من البكسلات الحقيقية اللي تحت شريط الحالة مباشرةً (أندرويد 8+)
    private void samplePixels() {
        if (Build.VERSION.SDK_INT < 26) return;
        if (pixBusy) return;
        try {
            View decor = getWindow().getDecorView();
            WindowInsetsCompat wi = ViewCompat.getRootWindowInsets(decor);
            if (wi == null) return;
            Insets b = wi.getInsets(WindowInsetsCompat.Type.systemBars());
            final int w = decor.getWidth();
            final int h = decor.getHeight();
            if (w <= 0 || h <= 0) return;
            int y = Math.min(h - 1, Math.max(0, b.top + 2));
            final Bitmap bmp = Bitmap.createBitmap(w, 1, Bitmap.Config.ARGB_8888);
            pixBusy = true;
            PixelCopy.request(getWindow(), new Rect(0, y, w, y + 1), bmp, new PixelCopy.OnPixelCopyFinishedListener() {
                @Override
                public void onPixelCopyFinished(int result) {
                    try {
                        if (result == PixelCopy.SUCCESS) {
                            int[] px = new int[w];
                            bmp.getPixels(px, 0, w, 0, 0, w, 1);
                            long r = 0, g = 0, bl = 0;
                            int n = 0;
                            for (int i = 0; i < w; i += 3) {
                                r += Color.red(px[i]);
                                g += Color.green(px[i]);
                                bl += Color.blue(px[i]);
                                n++;
                            }
                            if (n > 0) {
                                pixColor = Integer.valueOf(Color.rgb((int) (r / n), (int) (g / n), (int) (bl / n)));
                                pixAt = System.currentTimeMillis();
                            }
                        }
                    } catch (Exception ignored) {
                    }
                    pixBusy = false;
                    try {
                        bmp.recycle();
                    } catch (Exception ignored) {
                    }
                }
            }, handler);
        } catch (Exception e) {
            pixBusy = false;
        }
    }

    private void setBar(int color, boolean light) {
        light = classify(color, light);
        boolean changed = color != barColor || light != lightBars;
        if (!changed && !force) return;
        force = false;
        barColor = color;
        lightBars = light;
        if (topBar != null) topBar.setBackgroundColor(color);
        if (bottomBar != null) bottomBar.setBackgroundColor(color);
        getWindow().getDecorView().setBackgroundColor(color);
        try {
            WebView bw = getBridge().getWebView();
            if (bw != null) bw.setBackgroundColor(color);
        } catch (Exception ignored) {
        }
        if (changed) {
            getSharedPreferences("bars2", Context.MODE_PRIVATE).edit().putInt("color", color).putBoolean("light", light).apply();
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

    // الأيقونات: سودا لو الخلفية فاتحة، بيضا لو غامقة. بنفرضها دايمًا (Capacitor ممكن يرجّعها لوحده)
    private void applyBars() {
        try {
            Window w = getWindow();
            View decor = w.getDecorView();
            WindowInsetsControllerCompat c = WindowCompat.getInsetsController(w, decor);
            // الأيقونات بتتحدد من لون الشريط اللي ظاهر فعلاً، فمستحيل تبقى سودا على شريط أسود
            final boolean icons = classify(barColor, lightBars);
            boolean mismatch = c.isAppearanceLightStatusBars() != icons
                || c.isAppearanceLightNavigationBars() != icons;
            if (mismatch || tick % 5 == 0) {
                c.setAppearanceLightStatusBars(icons);
                c.setAppearanceLightNavigationBars(icons);
            }
            if (Build.VERSION.SDK_INT >= 29) {
                w.setNavigationBarContrastEnforced(false);
                w.setStatusBarContrastEnforced(false);
            }
        } catch (Exception ignored) {
        }
    }
}
