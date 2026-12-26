#!/usr/bin/env node
'use strict';

const path = require('node:path');
const { mkdir, readFile, writeFile } = require('node:fs/promises');

const root = path.resolve(__dirname, '..');
const androidRoot = path.join(root, 'android');
const res = path.join(androidRoot, 'app', 'src', 'main', 'res');
const manifestPath = path.join(androidRoot, 'app', 'src', 'main', 'AndroidManifest.xml');

const foreground = `<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FFFFFFFF" android:pathData="M54,15 L14,49 L14,91 L42,91 L42,65 L66,65 L66,91 L94,91 L94,49 Z"/>
    <path android:fillColor="#FF0FAE98" android:pathData="M54,22 L22,50 L22,83 L35,83 L35,57 L73,57 L73,83 L86,83 L86,50 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M28,49 L54,27 L80,49 L74,56 L54,39 L34,56 Z"/>
</vector>`;

const legacyIcon = `<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FF0F2B3F" android:pathData="M0,0 L108,0 L108,108 L0,108 Z"/>
    <path android:fillColor="#FF0FAE98" android:pathData="M54,14 L10,50 L10,96 L39,96 L39,66 L69,66 L69,96 L98,96 L98,50 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M18,49 L54,19 L90,49 L83,58 L54,34 L25,58 Z"/>
</vector>`;

const adaptiveIcon = `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>`;

async function put(relative, content) {
  const file = path.join(res, relative);
  await mkdir(path.dirname(file), { recursive: true });
  await writeFile(file, content, 'utf8');
}

async function main() {
  try {
    await readFile(manifestPath, 'utf8');
  } catch {
    throw new Error('مجلد Android غير موجود. نفّذ npx cap add android مرة واحدة أولاً.');
  }

  await put('drawable/ic_launcher_foreground.xml', foreground);
  await put('mipmap-anydpi/ic_launcher.xml', legacyIcon);
  await put('mipmap-anydpi-v26/ic_launcher.xml', adaptiveIcon);
  await put('mipmap-anydpi-v26/ic_launcher_round.xml', adaptiveIcon);
  await put('values/ic_launcher_colors.xml', `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#0F2B3F</color>
</resources>
`);

  let manifest = await readFile(manifestPath, 'utf8');
  const appTag = /<application\\b([^>]*)>/s;
  if (!appTag.test(manifest)) throw new Error('تعذر العثور على عنصر application في AndroidManifest.xml.');
  manifest = manifest.replace(appTag, (whole, attrs) => {
    const cleaned = attrs
      .replace(/\\s+android:icon="[^"]*"/, '')
      .replace(/\\s+android:roundIcon="[^"]*"/, '');
    return `<application${cleaned} android:icon="@mipmap/ic_launcher" android:roundIcon="@mipmap/ic_launcher_round">`;
  });
  await writeFile(manifestPath, manifest, 'utf8');
  console.log('تم تثبيت أيقونة DZ IMMO الأصلية لمشروع Android.');
}

main().catch(error => {
  console.error(error.message || error);
  process.exitCode = 1;
});
