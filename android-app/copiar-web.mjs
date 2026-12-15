// Copia la app web (carpeta superior) a android-app/www para empaquetarla
import fs from 'fs'; import path from 'path';
const src = path.resolve('..'), dst = path.resolve('www');
const files = ['index.html','config.js','manifest.webmanifest','sw.js','datos.html','privacidad.html','icon.svg','icon-192.png','icon-512.png',
  'sc-apagon.png','sc-gas_si.png','sc-policia.png','sc-robo.png'];
fs.mkdirSync(dst, { recursive: true });
for (const f of files) fs.copyFileSync(path.join(src, f), path.join(dst, f));
console.log(`Copiados ${files.length} archivos a ${dst}`);
