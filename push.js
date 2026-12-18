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

    // ===== تشخيص مؤقت: شريط على الشاشة بيوضّح كل مرحلة. امسح الجزء ده بعد ما تظبط =====
    var DEBUG = true;
    var dbgBox = null;
    function dbg(m) {
        if (!DEBUG) return;
        try {
            if (!dbgBox) {
                dbgBox = document.createElement('div');
                dbgBox.style.cssText = 'position:fixed;left:0;right:0;bottom:0;z-index:2147483647;background:#000c;color:#0f0;font:11px/1.5 monospace;padding:6px 8px;max-height:30vh;overflow:auto;direction:ltr;white-space:pre-wrap';
                dbgBox.onclick = function () { dbgBox.remove(); dbgBox = null; };
                document.body.appendChild(dbgBox);
            }
            dbgBox.textContent += m + '\n';
        } catch (e) {}
    }
    dbg('push.js loaded');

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
            if (!r.error) { savedKey = key; savedUser = u; dbg('4) RPC saved OK'); }
            else dbg('4) RPC ERROR: ' + (r.error.message || JSON.stringify(r.error)));
        } catch (e) { dbg('4) RPC EXC: ' + e); }
    }

    async function ask() {
        if (asked) return;
        asked = true;
        try {
            var perm = await P.checkPermissions();
            dbg('1) permission: ' + perm.receive);
            if (perm.receive === 'prompt' || perm.receive === 'prompt-with-rationale') perm = await P.requestPermissions();
            if (perm.receive === 'granted') { await P.register(); dbg('2) register() called, waiting for token'); }
            else dbg('1) NOT granted: ' + perm.receive);
        } catch (e) { asked = false; dbg('ASK EXC: ' + (e && e.message ? e.message : e)); }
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
        P.addListener('registration', function (t) { token = t && t.value; dbg('3) TOKEN received: ' + (token ? token.slice(0, 12) + '...' : 'empty')); save(); });
        P.addListener('registrationError', function (e) { asked = false; dbg('3) REGISTRATION ERROR: ' + JSON.stringify(e)); });
        P.addListener('pushNotificationReceived', function () {
            // التطبيق مفتوح: حدّث الجرس فوراً
            try { if (typeof window.s3RefreshNotifications === 'function') window.s3RefreshNotifications(); } catch (e) {}
        });
        P.addListener('pushNotificationActionPerformed', function (a) {
            var d = (a && a.notification && a.notification.data) || {};
            openFromTap(d);
        });
    } catch (e) { dbg('LISTENER EXC: ' + e); return; }

    setInterval(function () {
        if (uid()) { ask(); save(); } else if (savedUser) { save(); }
    }, 3000);
})();
