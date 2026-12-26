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
    <path android:fillColor="#FFFFFFFF" android:pathData="M54,18 L13,51 L19,58 L25,53 L25,89 L83,89 L83,53 L89,58 L95,51 Z"/>
    <path android:fillColor="#FF0B8F62" android:pathData="M54,29 L30,49 L30,83 L47,83 L47,62 L61,62 L61,83 L78,83 L78,49 Z"/>
    <path android:fillColor="#FFE53935" android:pathData="M54,18 L13,51 L19,58 L54,30 L89,58 L95,51 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M47,62 L61,62 L61,83 L47,83 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M36,53 L43,53 L43,60 L36,60 Z M65,53 L72,53 L72,60 L65,60 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M15,91 L93,91 L93,96 L15,96 Z"/>
    <path android:fillColor="#FFFFD54F" android:pathData="M54,38 C48,38 43,43 43,49 C43,55 48,60 54,60 C59,60 63,57 65,53 C63,56 60,57 57,57 C51,57 47,53 47,48 C47,44 50,40 54,38 Z"/>
    <path android:fillColor="#FFFFD54F" android:pathData="M67,42 L69,47 L74,47 L70,50 L72,55 L67,52 L63,55 L64,50 L60,47 L65,47 Z"/>
</vector>`;

const legacyIcon = `<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#FF073B2A" android:pathData="M0,0 L108,0 L108,108 L0,108 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M54,18 L13,51 L19,58 L25,53 L25,89 L83,89 L83,53 L89,58 L95,51 Z"/>
    <path android:fillColor="#FF0B8F62" android:pathData="M54,29 L30,49 L30,83 L47,83 L47,62 L61,62 L61,83 L78,83 L78,49 Z"/>
    <path android:fillColor="#FFE53935" android:pathData="M54,18 L13,51 L19,58 L54,30 L89,58 L95,51 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M47,62 L61,62 L61,83 L47,83 Z"/>
    <path android:fillColor="#FFFFFFFF" android:pathData="M36,53 L43,53 L43,60 L36,60 Z M65,53 L72,53 L72,60 L65,60 Z"/>
    <path android:fillColor="#FFFFD54F" android:pathData="M67,42 L69,47 L74,47 L70,50 L72,55 L67,52 L63,55 L64,50 L60,47 L65,47 Z"/>
</vector>`;

const adaptiveIcon = `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>`;

async function replaceDensityIcons() {
  const entries = await require('node:fs/promises').readdir(res, { withFileTypes: true });
  const densityDirs = entries
    .filter(entry => entry.isDirectory() && /^mipmap-(?:mdpi|hdpi|xhdpi|xxhdpi|xxxhdpi)(?:-v\\d+)?$/.test(entry.name))
    .map(entry => entry.name);

  for (const dir of densityDirs) {
    const folder = path.join(res, dir);
    const files = await require('node:fs/promises').readdir(folder);
    for (const name of files) {
      if (/^ic_launcher(?:_round|_foreground)?\\.png$/.test(name)) {
        await require('node:fs/promises').unlink(path.join(folder, name));
      }
    }
    await writeFile(path.join(folder, 'ic_launcher.xml'), legacyIcon, 'utf8');
    await writeFile(path.join(folder, 'ic_launcher_round.xml'), legacyIcon, 'utf8');
  }
  console.log('تم استبدال صور launcher القديمة في جميع كثافات أندرويد.');
}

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
  await replaceDensityIcons();

  let manifest = await readFile(manifestPath, 'utf8');
  const appTag = /<application\b([^>]*)>/s;
  if (!appTag.test(manifest)) throw new Error('تعذر العثور على عنصر application في AndroidManifest.xml.');
  manifest = manifest.replace(appTag, (whole, attrs) => {
    const cleaned = attrs
      .replace(/\s+android:icon="[^"]*"/, '')
      .replace(/\s+android:roundIcon="[^"]*"/, '');
    return `<application${cleaned} android:icon="@mipmap/ic_launcher" android:roundIcon="@mipmap/ic_launcher_round">`;
  });
  await writeFile(manifestPath, manifest, 'utf8');
  console.log('تم تثبيت أيقونة DZ IMMO الجديدة.');
}

main().catch(error => {
  console.error(error.message || error);
  process.exitCode = 1;
});
