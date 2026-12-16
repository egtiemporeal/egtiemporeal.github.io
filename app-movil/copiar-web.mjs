// Copia la app web (carpeta superior) a app-movil/www y la prepara para funcionar dentro de la app nativa:
// Leaflet y Supabase se incluyen en la propia app (funciona aunque no haya conexión al abrirla) y se carga nativo.js.
import fs from 'fs'; import path from 'path';
const src = path.resolve('..'), dst = path.resolve('www');
fs.rmSync(dst, { recursive: true, force: true }); fs.mkdirSync(path.join(dst, 'lib'), { recursive: true });
const files = ['index.html','i18n.js','nativo.js','manifest.webmanifest','sw.js','datos.html','privacidad.html','acerca.html',
  'icon.svg','icon-192.png','icon-512.png','sc-apagon.png','sc-gas_si.png','sc-policia.png','sc-robo.png'];
for (const f of files) if (fs.existsSync(path.join(src, f))) fs.copyFileSync(path.join(src, f), path.join(dst, f));
// Configuración: la real (config.js) o, si no existe, el ejemplo (modo demo)
const cfg = fs.existsSync(path.join(src, 'config.js')) ? 'config.js' : 'config.ejemplo.js';
fs.copyFileSync(path.join(src, cfg), path.join(dst, 'config.js'));
if (fs.existsSync(path.join(src, 'audio'))) fs.cpSync(path.join(src, 'audio'), path.join(dst, 'audio'), { recursive: true });
// Bibliotecas locales
fs.copyFileSync('node_modules/leaflet/dist/leaflet.js', path.join(dst, 'lib/leaflet.js'));
fs.copyFileSync('node_modules/leaflet/dist/leaflet.css', path.join(dst, 'lib/leaflet.css'));
fs.copyFileSync('node_modules/@supabase/supabase-js/dist/umd/supabase.js', path.join(dst, 'lib/supabase.js'));
for (const f of ['index.html', 'datos.html']) {
  const p = path.join(dst, f); if (!fs.existsSync(p)) continue;
  let s = fs.readFileSync(p, 'utf8');
  s = s.replace(/https:\/\/cdnjs\.cloudflare\.com\/ajax\/libs\/leaflet\/[\d.]+\/leaflet(\.min)?\.css/g, 'lib/leaflet.css')
       .replace(/https:\/\/cdnjs\.cloudflare\.com\/ajax\/libs\/leaflet\/[\d.]+\/leaflet(\.min)?\.js/g, 'lib/leaflet.js')
       .replace(/https:\/\/cdn\.jsdelivr\.net\/npm\/@supabase\/supabase-js@[\d.]+\/dist\/umd\/supabase(\.min)?\.js/g, 'lib/supabase.js');
  fs.writeFileSync(p, s);
}
console.log(`App web copiada a ${dst} (configuración: ${cfg})`);
