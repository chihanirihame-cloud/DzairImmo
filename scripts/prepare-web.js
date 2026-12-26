const path = require('node:path');
const { copyFile, mkdir } = require('node:fs/promises');

const root = path.resolve(__dirname, '..');
const webDir = path.join(root, 'www');
const webFiles = ['index.html', 'manifest.json', 'icon.svg', 'sw.js'];

async function prepareWebAssets() {
  await mkdir(webDir, { recursive: true });
  await Promise.all(webFiles.map(file => copyFile(path.join(root, file), path.join(webDir, file))));
  console.log(`Prepared ${webFiles.length} web assets in ${webDir}.`);
}

prepareWebAssets().catch(error => {
  console.error('Failed to prepare Capacitor web assets.', error);
  process.exitCode = 1;
});
