'use strict';

const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync('index.html', 'utf8');
const scripts = [...html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)];
if (!scripts.length) throw new Error('لم يتم العثور على JavaScript داخل index.html.');

const inlineScript = scripts[scripts.length - 1][1];
new vm.Script(inlineScript, { filename: 'index.html:inline-script' });

const requiredIds = ['toast', 'cards', 'publishForm', 'detailContent', 'compareContent', 'verificationModal'];
for (const id of requiredIds) {
  if (!html.includes('id="' + id + '"') && !html.includes("id='" + id + "'")) {
    throw new Error('عنصر أساسي مفقود من الصفحة: ' + id);
  }
}

console.log('فحص JavaScript وعناصر الواجهة الأساسية ناجح.');
