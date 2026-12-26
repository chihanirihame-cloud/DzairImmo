# أيقونة Android وبناء DZ IMMO

## إعداد Android لأول مرة
من جذر المشروع، وبعد تثبيت Node.js وAndroid Studio:

```bash
npm install
npx cap add android
npm run android:sync
npx cap open android
```

ينشئ الأمر `android:sync` ملفات الويب، يزامنها مع Capacitor، ثم يثبت أيقونة التطبيق داخل مشروع Android.

## إنشاء APK
من Android Studio افتح **Build > Build Bundle(s) / APK(s) > Build APK(s)**.
بعد نجاح البناء ستجد ملف APK داخل مجلد `android/app/build/outputs/apk/`.

## ملاحظات مهمة
- يجب تشغيل `npx cap add android` مرة واحدة فقط إذا لم يكن مجلد `android/` موجوداً.
- عند تعديل الواجهة لاحقاً، أعد تشغيل `npm run android:sync` قبل بناء APK.
- لا يحتوي المستودع حالياً على إعداد اتصال خلفي مكتمل؛ الإعلانات التجريبية والمسودات والمفضلة محلية على الجهاز.
- لا تضع مفاتيح Supabase السرية أو مفاتيح service-role داخل تطبيق Android.
