// ================= إشعارات الموبايل (Push) لتطبيق 3S =================
// بيشتغل بس جوه تطبيق الأندرويد (Capacitor). في المتصفح العادي ما بيعملش حاجة.
// لازم يتحمّل بعد notifications.js في index.html.
(function () {
    'use strict';
    var cap = window.Capacitor;
    var isNative = false;
    try { isNative = !!(cap && typeof cap.isNativePlatform === 'function' && cap.isNativePlatform()); } catch (e) {}
    if (!isNative) return;

    var P = null;
    try { P = (cap.Plugins && cap.Plugins.PushNotifications) || cap.registerPlugin('PushNotifications'); } catch (e) {}
    if (!P) return;

    var token = null;
    var savedKey = '';          // آخر (مستخدم + توكن) اتسجّل بنجاح
    var savedUser = null;       // آخر مستخدم اتسجّل له التوكن
    var asked = false;
    var pendingTap = null;

    function uid() {
        try { return (typeof currentUserId !== 'undefined' && currentUserId) ? String(currentUserId) : null; } catch (e) { return null; }
    }

    async function save() {
        var u = uid();
        if (!token) return;
        if (!u) {
            // المستخدم عمل خروج: نشيل التوكن من حسابه عشان إشعاراته ماتوصلش للجهاز ده
            if (savedUser) {
                try { await supabaseClient.rpc('remove_device_token', { p_token: token }); } catch (e) {}
                savedUser = null; savedKey = '';
            }
            return;
        }
        var key = u + '|' + token;
        if (key === savedKey) return;
        try {
            var r = await supabaseClient.rpc('register_device_token', { p_user_id: u, p_token: token, p_platform: 'android' });
            if (!r.error) { savedKey = key; savedUser = u; }
        } catch (e) {}
    }

    async function ask() {
        if (asked) return;
        asked = true;
        try {
            var perm = await P.checkPermissions();
            if (perm.receive === 'prompt' || perm.receive === 'prompt-with-rationale') perm = await P.requestPermissions();
            if (perm.receive === 'granted') await P.register();
        } catch (e) { asked = false; }
    }

    function openFromTap(data) {
        pendingTap = {
            kind: data.kind || '',
            order_type: data.order_type || '',
            order_id: data.order_id !== undefined && data.order_id !== '' ? Number(data.order_id) : null
        };
        tryOpen(0);
    }
    function tryOpen(n) {
        if (!pendingTap) return;
        if (uid() && typeof window.s3GoNotification === 'function') {
            var p = pendingTap; pendingTap = null;
            try { window.s3GoNotification(p); } catch (e) {}
            return;
        }
        if (n < 40) setTimeout(function () { tryOpen(n + 1); }, 500); // لحد ~20 ثانية (التطبيق كان مقفول)
    }

    try {
        P.addListener('registration', function (t) { token = t && t.value; save(); });
        P.addListener('registrationError', function () { asked = false; });
        P.addListener('pushNotificationReceived', function () {
            // التطبيق مفتوح: حدّث الجرس فوراً
            try { if (typeof window.s3RefreshNotifications === 'function') window.s3RefreshNotifications(); } catch (e) {}
        });
        P.addListener('pushNotificationActionPerformed', function (a) {
            var d = (a && a.notification && a.notification.data) || {};
            openFromTap(d);
        });
    } catch (e) { return; }

    setInterval(function () {
        if (uid()) { ask(); save(); } else if (savedUser) { save(); }
    }, 3000);
})();
