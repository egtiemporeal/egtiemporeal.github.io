// Ajusta el proyecto iOS generado por Capacitor (se ejecuta en un Mac o en el servidor macOS de GitHub):
//  · textos de los permisos (ubicación, micrófono, cámara, fotos) · iPhone y iPad en todas las orientaciones
//  · enlaces egtiemporeal://  · notificaciones push con Firebase (GoogleService-Info.plist, AppDelegate, entitlements)
import fs from 'fs';
const plist = 'ios/App/App/Info.plist', pbx = 'ios/App/App.xcodeproj/project.pbxproj', del = 'ios/App/App/AppDelegate.swift';

// 1. Info.plist
let s = fs.readFileSync(plist, 'utf8');
const add = (k, v) => { if (!s.includes(`<key>${k}</key>`)) s = s.replace(/<\/dict>\s*<\/plist>\s*$/, `\t<key>${k}</key>\n\t${v}\n</dict>\n</plist>\n`); };
add('NSLocationWhenInUseUsageDescription', '<string>EG Tiempo Real usa su ubicación para registrar dónde ocurre lo que usted reporta y mostrarle lo que pasa cerca.</string>');
add('NSMicrophoneUsageDescription', '<string>Para grabar una nota de voz en su reporte, si usted lo decide.</string>');
add('NSCameraUsageDescription', '<string>Para hacer una foto del incidente que reporta, si usted lo decide.</string>');
add('NSPhotoLibraryUsageDescription', '<string>Para adjuntar una foto de su galería al reporte, si usted lo decide.</string>');
add('UISupportedInterfaceOrientations~ipad', '<array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>');
add('CFBundleURLTypes', '<array><dict><key>CFBundleURLName</key><string>gq.egtiemporeal.app</string><key>CFBundleURLSchemes</key><array><string>egtiemporeal</string></array></dict></array>');
add('LSApplicationQueriesSchemes', '<array><string>whatsapp</string><string>tel</string><string>sms</string><string>comgooglemaps</string></array>');
add('UIBackgroundModes', '<array><string>remote-notification</string></array>');
add('ITSAppUsesNonExemptEncryption', '<false/>');   // solo HTTPS estándar: evita la pregunta de exportación en cada subida
fs.writeFileSync(plist, s);

// 2. AppDelegate: reenviar a Firebase el registro de notificaciones
let a = fs.readFileSync(del, 'utf8');
if (!a.includes('FirebaseMessagingPlugin')) {
  a = a.replace(/^import UIKit\s*$/m, 'import UIKit\nimport FirebaseMessagingPlugin');
  if (!a.includes('import FirebaseMessagingPlugin')) a = 'import FirebaseMessagingPlugin\n' + a;
  a = a.replace(/\}\s*$/, `
    // Notificaciones push (Firebase Cloud Messaging)
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        NotificationCenter.default.post(name: .capacitorDidRegisterForRemoteNotifications, object: deviceToken)
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .capacitorDidFailToRegisterForRemoteNotifications, object: error)
    }
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any], fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        FirebaseMessagingPlugin.handleRemoteNotificationReceived(userInfo, completionHandler: completionHandler)
    }
}
`);
  fs.writeFileSync(del, a);
}

// 3. Permiso de notificaciones (entitlements) y archivo de Firebase dentro del proyecto
fs.writeFileSync('ios/App/App/App.entitlements', `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>aps-environment</key>
\t<string>production</string>
</dict>
</plist>
`);
let p = fs.readFileSync(pbx, 'utf8');
if (!p.includes('CODE_SIGN_ENTITLEMENTS')) p = p.replace(/(\s*)INFOPLIST_FILE = App\/Info\.plist;/g, '$1CODE_SIGN_ENTITLEMENTS = App/App.entitlements;$1INFOPLIST_FILE = App/Info.plist;');
const gs = 'GoogleService-Info.plist';
if (fs.existsSync(gs)) fs.copyFileSync(gs, 'ios/App/App/' + gs);
if (fs.existsSync('ios/App/App/' + gs) && !p.includes(gs)) {
  const FR = 'E6A5F0010000000000000001', BF = 'E6A5F0010000000000000002';
  p = p.replace(/(\t\t\w+ \/\* public in Resources \*\/ = \{isa = PBXBuildFile;[^\n]*\n)/, `$1\t\t${BF} /* ${gs} in Resources */ = {isa = PBXBuildFile; fileRef = ${FR} /* ${gs} */; };\n`)
       .replace(/(\t\t\w+ \/\* public \*\/ = \{isa = PBXFileReference;[^\n]*\n)/, `$1\t\t${FR} /* ${gs} */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = ${gs}; sourceTree = "<group>"; };\n`)
       .replace(/(\t\t\t\t\w+ \/\* public \*\/,\n)/, `$1\t\t\t\t${FR} /* ${gs} */,\n`)
       .replace(/(\t\t\t\t\w+ \/\* public in Resources \*\/,\n)/, `$1\t\t\t\t${BF} /* ${gs} in Resources */,\n`);
  if (!p.includes(`${BF} /* ${gs} in Resources */,`)) throw new Error('No se pudo añadir GoogleService-Info.plist al proyecto');
}
fs.writeFileSync(pbx, p);
console.log(`iOS preparado (Firebase: ${fs.existsSync('ios/App/App/' + gs) ? 'sí' : 'no, sin notificaciones'}).`);
