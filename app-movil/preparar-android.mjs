// Ajusta el proyecto Android generado por Capacitor:
//  · permisos (GPS, notificaciones, vibración) · enlaces egtiemporeal.github.io y egtiemporeal:// que abren la app
//  · teléfonos y tabletas, cualquier orientación · número de versión y firma (variables de entorno)
import fs from 'fs';
const man = 'android/app/src/main/AndroidManifest.xml';
let s = fs.readFileSync(man, 'utf8');
for (const x of ['ACCESS_FINE_LOCATION','ACCESS_COARSE_LOCATION','POST_NOTIFICATIONS','VIBRATE','ACCESS_NETWORK_STATE','INTERNET','RECORD_AUDIO','MODIFY_AUDIO_SETTINGS','CAMERA'])
  if (!s.includes(`android.permission.${x}"`)) s = s.replace('</manifest>', `    <uses-permission android:name="android.permission.${x}" />\n</manifest>`);
if (!s.includes('android.hardware.location.gps'))
  s = s.replace('</manifest>', '    <uses-feature android:name="android.hardware.location.gps" android:required="false" />\n    <uses-feature android:name="android.hardware.telephony" android:required="false" />\n    <uses-feature android:name="android.hardware.camera" android:required="false" />\n    <uses-feature android:name="android.hardware.microphone" android:required="false" />\n</manifest>');
if (!s.includes('<queries>'))
  s = s.replace('</manifest>', `    <queries>
        <intent><action android:name="android.intent.action.VIEW" /><data android:scheme="https" /></intent>
        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>
        <intent><action android:name="android.intent.action.SENDTO" /><data android:scheme="sms" /></intent>
        <package android:name="com.whatsapp" />
        <package android:name="com.google.android.apps.maps" />
    </queries>
</manifest>`);
const host = (process.env.EGTR_HOST || 'egtiemporeal.github.io').replace(/^https?:\/\//, '').replace(/\/.*$/, '');
if (!s.includes('android:scheme="egtiemporeal"'))
  s = s.replace(/(<category android:name="android.intent.category.LAUNCHER" \/>\s*<\/intent-filter>)/, `$1

            <intent-filter android:autoVerify="true">
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="https" android:host="${host}" />
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="egtiemporeal" />
            </intent-filter>`);
s = s.replace('<application', '<application android:resizeableActivity="true"').replace(/android:resizeableActivity="true"\s+android:resizeableActivity="true"/, 'android:resizeableActivity="true"');
fs.writeFileSync(man, s);

// Versión y firma
const gp = 'android/app/build.gradle';
let g = fs.readFileSync(gp, 'utf8');
const code = parseInt(process.env.EGTR_VERSION_CODE || '1', 10), name = process.env.EGTR_VERSION_NAME || '3.0';
g = g.replace(/versionCode \d+/, `versionCode ${code}`).replace(/versionName "[^"]*"/, `versionName "${name}"`);
if (!g.includes('signingConfigs')) {
  g = g.replace(/buildTypes \{\s*release \{/, `signingConfigs {
        release {
            if (System.getenv("EGTR_KEYSTORE")) {
                storeFile file(System.getenv("EGTR_KEYSTORE"))
                storePassword System.getenv("EGTR_KEYSTORE_PASSWORD")
                keyAlias System.getenv("EGTR_KEY_ALIAS")
                keyPassword System.getenv("EGTR_KEY_PASSWORD")
            }
        }
    }
    buildTypes {
        release {
            if (System.getenv("EGTR_KEYSTORE")) signingConfig signingConfigs.release`);
}
fs.writeFileSync(gp, g);

// Colores de la barra de estado y del arranque
const col = 'android/app/src/main/res/values/colors.xml';
if (!fs.existsSync(col)) fs.writeFileSync(col, `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="colorPrimary">#24543a</color>
    <color name="colorPrimaryDark">#1b3f2b</color>
    <color name="colorAccent">#1a5590</color>
</resources>
`);
console.log(`Android preparado: versión ${name} (${code}), enlaces https://${host}/ y egtiemporeal://`);
