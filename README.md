# DzairImmo

تطبيق داري للعقارات - الجزائر.

## بناء ملفات الويب

```sh
npm install
npm run build
```

ينشئ الأمر مجلد `www` الذي يستخدمه Capacitor ويضع فيه ملفات التطبيق الثابتة.

## Android

بعد إعداد Android SDK وJava 17، أضف منصة Android مرة واحدة ثم حدّث ملفات التطبيق:

```sh
npx cap add android
npx cap sync android
```
