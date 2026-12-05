# تطبيق 3S (أندرويد)

التطبيق بيفتح موقع 3S (https://electricityplatform.github.io/eg/) جوه شاشة التطبيق نفسها من غير شريط Chrome.
أي تعديل على الموقع بينزل للتطبيق لوحده، ومش محتاج تبني APK جديد.

## بناء APK جديد
1. Actions ← Build 3S APK ← Run workflow.
2. استنى حوالي 10 دقايق.
3. من الصفحة الرئيسية للريبو ← Releases ← حمّل 3S.apk.

## المفتاح (مهم)
- التحديث بيتثبت فوق النسخة القديمة بس لو نفس المفتاح (signing.keystore) ونفس الـ appId.
- المفتاح في ملف signing.keystore في جذر الريبو (الريبو لازم يفضل Private)،
  والباسوردات في Settings ← Secrets and variables ← Actions:
  KEYSTORE_PASSWORD و KEY_ALIAS و KEY_PASSWORD.
- لو مفيش signing.keystore البناء بيعمل مفتاح جديد وبيحطه في Artifact اسمه NEW-KEYSTORE. احفظه وارفعه كـ signing.keystore.

## ملفات
- capacitor.config.json: اسم التطبيق والرابط والألوان.
- assets/: الأيقونة وشاشة البداية.
- scripts/: ضبط رقم النسخة وتوقيع الـ APK.
