// Añade los permisos de ubicación, vibración y notificaciones al AndroidManifest.xml
import fs from 'fs';
const p = 'android/app/src/main/AndroidManifest.xml';
let s = fs.readFileSync(p, 'utf8');
const perms = ['ACCESS_FINE_LOCATION','ACCESS_COARSE_LOCATION','VIBRATE','POST_NOTIFICATIONS','INTERNET'];
for (const x of perms) if (!s.includes(`android.permission.${x}"`))
  s = s.replace('</manifest>', `    <uses-permission android:name="android.permission.${x}" />\n</manifest>`);
fs.writeFileSync(p, s); console.log('Permisos añadidos:', perms.join(', '));
