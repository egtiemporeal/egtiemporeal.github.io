// Ajusta el proyecto iOS (solo en un Mac con Xcode): textos de permisos, iPhone + iPad, enlaces egtiemporeal://
import fs from 'fs';
const p = 'ios/App/App/Info.plist';
let s = fs.readFileSync(p, 'utf8');
const add = (k, v) => { if (!s.includes(`<key>${k}</key>`)) s = s.replace(/<\/dict>\s*<\/plist>\s*$/, `\t<key>${k}</key>\n\t${v}\n</dict>\n</plist>\n`); };
add('NSLocationWhenInUseUsageDescription', '<string>EG Tiempo Real usa su ubicación para registrar dónde ocurre lo que usted reporta y mostrarle lo que pasa cerca.</string>');
add('NSMicrophoneUsageDescription', '<string>Para grabar una nota de voz en su reporte, si usted lo decide.</string>');
add('NSCameraUsageDescription', '<string>Para hacer una foto del incidente que reporta, si usted lo decide.</string>');
add('NSPhotoLibraryUsageDescription', '<string>Para adjuntar una foto de su galería al reporte, si usted lo decide.</string>');
add('UISupportedInterfaceOrientations~ipad', '<array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>');
add('CFBundleURLTypes', '<array><dict><key>CFBundleURLName</key><string>gq.egtiemporeal.app</string><key>CFBundleURLSchemes</key><array><string>egtiemporeal</string></array></dict></array>');
add('LSApplicationQueriesSchemes', '<array><string>whatsapp</string><string>tel</string><string>comgooglemaps</string></array>');
add('UIBackgroundModes', '<array><string>remote-notification</string></array>');
fs.writeFileSync(p, s);
console.log('iOS preparado. En Xcode: Signing & Capabilities → su equipo de Apple, y añada «Push Notifications».');
