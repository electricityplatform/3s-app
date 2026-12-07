// بيتحقن جوه صفحة الموقع من MainActivity (من غير ما نغيّر في الموقع نفسه).
// 1) بيخلي التحميل (blob / data / رابط ملف / زرار download / window.print) يشتغل جوه التطبيق.
// 2) بيرجّع لون خلفية الصفحة (window.__s3bg) عشان شريط الحالة وشريط التنقل.
(function () {
  if (window.__s3dl) return;
  if (!window.S3Android) return;
  window.__s3dl = true;
  var A = window.S3Android;
  try { A.hello(); } catch (e) {}
  var blobs = {};
  var FILE_EXT = ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'zip', 'rar', 'csv'];

  function isFileUrl(u) {
    try {
      var p = new URL(u, location.href).pathname.toLowerCase();
      var i = p.lastIndexOf('.');
      return i >= 0 && FILE_EXT.indexOf(p.substring(i + 1)) >= 0;
    } catch (e) { return false; }
  }

  // نحتفظ بالـ Blob اللي بيتعمل له رابط، عشان نقدر نقراه بسهولة وقت الضغط
  var origCreate = URL.createObjectURL;
  URL.createObjectURL = function (obj) {
    var u = origCreate.apply(URL, arguments);
    try { if (obj instanceof Blob) blobs[u] = obj; } catch (e) {}
    return u;
  };
  var origRevoke = URL.revokeObjectURL;
  URL.revokeObjectURL = function (u) {
    setTimeout(function () { delete blobs[u]; }, 60000);
    return origRevoke.apply(URL, arguments);
  };

  function sendBlob(blob, name) {
    var reader = new FileReader();
    reader.onload = function () {
      try {
        var s = String(reader.result);
        var b64 = s.substring(s.indexOf(',') + 1);
        A.saveBegin(name || '', blob.type || '');
        var CH = 393216; // مضاعف 4 عشان الـ base64 يتفك صح لكل جزء
        for (var p = 0; p < b64.length; p += CH) A.saveChunk(b64.substring(p, p + CH));
        A.saveEnd();
      } catch (e) { A.toast('تعذر حفظ الملف'); }
    };
    reader.onerror = function () { A.toast('تعذر حفظ الملف'); };
    reader.readAsDataURL(blob);
  }

  function saveUrl(url, name) {
    name = name || '';
    if (url.indexOf('blob:') === 0 && blobs[url]) { sendBlob(blobs[url], name); return; }
    if (url.indexOf('blob:') === 0 || url.indexOf('data:') === 0) {
      fetch(url).then(function (r) { return r.blob(); })
        .then(function (b) { sendBlob(b, name); })
        .catch(function () { A.toast('تعذر حفظ الملف'); });
      return;
    }
    A.downloadUrl(new URL(url, location.href).href, name);
  }

  window.__s3save = function (u) { saveUrl(String(u), ''); };

  function shouldHandle(a) {
    var h = a.href || '';
    if (!h) return false;
    if (h.indexOf('blob:') === 0 || h.indexOf('data:') === 0) return true;
    if (a.hasAttribute('download')) return true;
    return h.indexOf('http') === 0 && isFileUrl(h);
  }

  // لما الكود بتاع الموقع يعمل a.click() أو dispatchEvent على لينك مش متركّب في الصفحة
  var origClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (shouldHandle(this)) { saveUrl(this.href, this.getAttribute('download')); return; }
    return origClick.apply(this, arguments);
  };
  var origDispatch = EventTarget.prototype.dispatchEvent;
  HTMLAnchorElement.prototype.dispatchEvent = function (ev) {
    if (ev && ev.type === 'click' && shouldHandle(this)) {
      saveUrl(this.href, this.getAttribute('download'));
      return true;
    }
    return origDispatch.apply(this, arguments);
  };

  // ضغطة حقيقية على لينك
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a') : null;
    if (a && shouldHandle(a)) {
      e.preventDefault();
      e.stopPropagation();
      saveUrl(a.href, a.getAttribute('download'));
    }
  }, true);

  // ---- معاينة صفحة الطباعة جوه التطبيق (بديل النافذة الجديدة) ----
  var overlay = null;
  function closePreview() {
    if (overlay && overlay.parentNode) overlay.parentNode.removeChild(overlay);
    overlay = null;
  }
  function showPreview(html) {
    closePreview();
    overlay = document.createElement('div');
    overlay.style.cssText = 'position:fixed;left:0;top:0;right:0;bottom:0;z-index:2147483647;background:#fff;display:flex;flex-direction:column;';
    var bar = document.createElement('div');
    bar.style.cssText = 'display:flex;gap:8px;padding:8px 10px;padding-top:calc(8px + env(safe-area-inset-top, 0px));background:#111;direction:rtl;';
    function btn(label, fn) {
      var b = document.createElement('button');
      b.textContent = label;
      b.style.cssText = 'flex:1;padding:10px;border:0;border-radius:8px;font-size:15px;background:#2b2b2b;color:#fff;';
      b.onclick = fn;
      return b;
    }
    bar.appendChild(btn('طباعة / حفظ PDF', function () { A.printHtml(html, location.href); }));
    bar.appendChild(btn('إغلاق', closePreview));
    var fr = document.createElement('iframe');
    fr.style.cssText = 'flex:1;border:0;width:100%;background:#fff;margin-bottom:env(safe-area-inset-bottom, 0px);';
    fr.onload = function () {
      try { fr.contentWindow.print = function () { A.printHtml(html, location.href); }; } catch (e) {}
    };
    fr.srcdoc = html;
    overlay.appendChild(bar);
    overlay.appendChild(fr);
    document.body.appendChild(overlay);
  }

  // نافذة وهمية: الكود اللي بيعمل window.open('') ثم document.write(...) ثم print()
  function makeFakeWindow() {
    var buf = '';
    var fw = { closed: false, onload: null };
    var loc = {};
    Object.defineProperty(loc, 'href', {
      get: function () { return ''; },
      set: function (u) { openUrl(String(u)); }
    });
    loc.assign = function (u) { openUrl(String(u)); };
    loc.replace = function (u) { openUrl(String(u)); };
    fw.location = loc;
    fw.document = {
      open: function () { buf = ''; return fw.document; },
      write: function () { for (var i = 0; i < arguments.length; i++) buf += arguments[i]; },
      writeln: function () { for (var i = 0; i < arguments.length; i++) buf += arguments[i]; buf += '\n'; },
      close: function () {
        showPreview(buf);
        setTimeout(function () { try { if (typeof fw.onload === 'function') fw.onload(); } catch (e) {} }, 50);
      },
      title: ''
    };
    fw.focus = function () {};
    fw.blur = function () {};
    fw.print = function () { A.printHtml(buf, location.href); };
    fw.close = function () { fw.closed = true; };
    fw.addEventListener = function (t, f) { if (t === 'load') fw.onload = f; };
    return fw;
  }

  function stubWindow() {
    return { closed: false, focus: function () {}, blur: function () {}, close: function () {},
             print: function () { A.print(); }, document: { write: function () {}, writeln: function () {}, open: function () {}, close: function () {} } };
  }

  // رابط عادي: نفس الموقع نفتحه هنا، موقع تاني نفتحه في المتصفح
  function openUrl(u) {
    var full;
    try { full = new URL(u, location.href); } catch (e) { return; }
    if (full.origin === location.origin) location.href = full.href;
    else A.openExternal(full.href);
  }

  // window.open(...) لملف أو blob أو صفحة
  var origOpen = window.open;
  window.open = function (url) {
    try {
      var u = (url === undefined || url === null) ? '' : String(url);
      if (u === '' || u === 'about:blank') return makeFakeWindow();
      if (u.indexOf('blob:') === 0 || u.indexOf('data:') === 0) { saveUrl(u, ''); return null; }
      if (isFileUrl(u)) { saveUrl(u, ''); return null; }
      openUrl(u);
      return stubWindow();
    } catch (e) {}
    return origOpen.apply(window, arguments);
  };

  // لو زرار الـ PDF بيستخدم window.print()، نفتح نافذة الطباعة بتاعت أندرويد (فيها "حفظ كـ PDF")
  window.print = function () { A.print(); };

  // الموقع بيطبع من iframe مخفي: f.contentWindow.print() (ده مبيشتغلش في WebView).
  // بنغلّف contentWindow بحيث print بتاع أي iframe يطبع محتواه عن طريق أندرويد.
  try {
    var cwDesc = Object.getOwnPropertyDescriptor(HTMLIFrameElement.prototype, 'contentWindow');
    if (cwDesc && cwDesc.get) {
      Object.defineProperty(HTMLIFrameElement.prototype, 'contentWindow', {
        configurable: true,
        enumerable: cwDesc.enumerable,
        get: function () {
          var w = cwDesc.get.call(this);
          var self = this;
          try {
            if (w && !w.__s3p) {
              w.__s3p = true;
              w.print = function () {
                try {
                  var d = self.contentDocument;
                  A.printHtml('<!DOCTYPE html>' + d.documentElement.outerHTML, location.href);
                } catch (e) { A.print(); }
              };
            }
          } catch (e) {}
          return w;
        }
      });
    }
  } catch (e) {}

  // وضع الصفحة من علامة الموقع نفسه (بتتحط في أول <head> قبل تحميل أي CSS): 'dark' أو 'light' أو ''
  window.__s3theme = function () {
    try {
      var r = document.documentElement;
      var t = r.getAttribute('data-theme') || '';
      if (t.indexOf('dark') >= 0) return 'dark';
      if (t.indexOf('light') >= 0) return 'light';
      if (r.classList.contains('dark')) return 'dark';
      return '';
    } catch (e) { return ''; }
  };

  // لون خلفية الصفحة "r,g,b" أو '' لو مش عارف
  window.__s3bg = function () {
    try {
      var cv = document.createElement('canvas');
      cv.width = 1; cv.height = 1;
      var cx = cv.getContext('2d', { willReadFrequently: true });
      var rgb = function (e) {
        if (!e) return null;
        var s = getComputedStyle(e).backgroundColor;
        if (!s || s === 'transparent') return null;
        cx.clearRect(0, 0, 1, 1);
        cx.fillStyle = '#000';
        cx.fillStyle = s; // الكانفس بيفهم كل صيغ الألوان (oklch, color-mix, ...)
        cx.fillRect(0, 0, 1, 1);
        var d = cx.getImageData(0, 0, 1, 1).data;
        if (d[3] < 128) return null;
        return [d[0], d[1], d[2]];
      };
      var r = rgb(document.body) || rgb(document.documentElement);
      if (!r) {
        var e = document.elementFromPoint(Math.floor(window.innerWidth / 2), 2);
        while (e && !r) { r = rgb(e); e = e.parentElement; }
      }
      if (!r) {
        var root = document.documentElement;
        var cs = (getComputedStyle(root).colorScheme || '').toLowerCase();
        var t = (root.className + ' ' + (root.getAttribute('data-theme') || '') + ' ' +
                 (document.body ? document.body.className : '')).toLowerCase();
        if (cs === 'dark' || t.indexOf('dark') >= 0) r = [7, 10, 8];
        else if (cs === 'light' || t.indexOf('light') >= 0) r = [255, 255, 255];
      }
      return r ? r.join(',') : '';
    } catch (e) { return ''; }
  };
})();
