# EG Tiempo Real · versión 2.6

Esta app sirve para que la ciudadanía reporte en tiempo real, desde el móvil, lo que pasa en las ciudades de Guinea Ecuatorial: controles en vía, combustible, apagones, robos, cortes de agua, accidentes y vías cortadas. Cada reporte guarda las coordenadas GPS de quien lo envía.

## Novedades de la v2

| Área | Qué cambia |
|---|---|
| Rapidez | Accesos directos en el icono: al mantenerlo pulsado aparecen Apagón, Combustible, Control y Robo. Un segundo toque opcional da detalle (gasoil/gasolina, cola, toda la zona…). Si no se toca nada, el reporte se envía solo a los 6 s. La app vibra al confirmar y los botones son de alto contraste |
| Fiabilidad | Varios reportes del mismo hecho se agrupan en un solo punto con la marca «N reportes · confirmado». El punto del suceso puede ser distinto de la posición de quien reporta (botón «Ajustar punto», máximo 2 km). Los reportes de combustible se ajustan a la gasolinera conocida y cada reporte muestra el nombre del barrio. Cada dispositivo tiene una reputación. Hay un panel de moderación |
| Cierres automáticos | «Volvió la luz» cierra los apagones a menos de 600 m. «Con combustible» y «sin combustible» se anulan entre sí en la misma estación |
| Redes débiles | Cola sin conexión con envío posterior. Respaldo por SMS. Mapa sin conexión, si se usa un proveedor de mapas que lo permita |
| Avisos | «Mis lugares» (hasta 5): avisa de lo que ocurre a menos de 1 km, con la app abierta o en segundo plano (push). Una barra muestra el resumen de la ciudad |
| Seguridad | Los robos se publican 10 min después, con la posición desplazada unos 100 m. Si el GPS indica que el usuario va en vehículo, la app avisa de que no use el teléfono al conducir. Hay página de privacidad. La ubicación del informante se borra a los 30 días |
| Institucional | Página de datos abiertos con estadísticas agregadas y exportación CSV. Interfaz en español y francés, basada en iconos |
| Android | Proyecto Capacitor para generar la app nativa (APK / Play Store) con el mismo código |

## Archivos

| Archivo | Uso |
|---|---|
| index.html | App móvil |
| config.js | Su configuración: Supabase, SMS, mapas, push y teléfonos. **Consérvelo al actualizar** |
| supabase.sql | Base de datos. Se puede volver a ejecutar y migra la v1 |
| admin.html | Panel de moderación (reportes, gasolineras, barrios, dispositivos) |
| datos.html | Datos abiertos y estadísticas |
| privacidad.html | Privacidad y condiciones. Debe completar los datos de contacto y someterla a revisión jurídica |
| supabase/functions/ | Funciones del servidor: `notificar` (avisos push) y `sms-entrante` (reportes por SMS) |
| android-app/ | Empaquetado como app Android |

---

## A. Actualizar desde la v1 (PowerShell)

```powershell
# 1. Guardar su configuración actual
Copy-Item D:\eg-tiempo-real\config.js D:\config-v1-copia.js

# 2. Descomprimir la v2 y copiarla encima
Expand-Archive "$env:USERPROFILE\Downloads\EG-Tiempo-Real-v2.zip" -DestinationPath "$env:TEMP\egtr2" -Force
Copy-Item "$env:TEMP\egtr2\eg-tiempo-real\*" D:\eg-tiempo-real -Recurse -Force

# 3. config.js es nuevo: si en la v1 había puesto la URL y la clave de Supabase, vuelva a pegarlas
notepad D:\eg-tiempo-real\config.js

# 4. Publicar
cd D:\eg-tiempo-real
git add .
git commit -m "EG Tiempo Real v2"
git push
```

5. En Supabase, abra SQL Editor, pegue `supabase.sql` completo y pulse **Run**. Conserva los datos de la v1.
6. En el móvil, cierre la app y vuelva a abrirla dos veces para que cargue la v2.

## B. Probar en el PC (modo demo)

```powershell
cd D:\eg-tiempo-real
python -m http.server 8080
```
Abra http://localhost:8080 . Para probar el panel de moderación y los datos reales necesita Supabase (apartado C).

## C. Base de datos y moderadores

1. En Supabase, abra SQL Editor, pegue `supabase.sql` y pulse **Run**.
2. En Project Settings → API, copie la **Project URL** y la clave **anon public** en `config.js`.
3. Cree el moderador: en Authentication → Users → **Add user**, ponga un correo y una contraseña. Después ejecute en SQL Editor:
   ```sql
   insert into public.admins (user_id) select id from auth.users where email = 'su_correo@dominio' on conflict do nothing;
   ```
4. Limpieza nocturna: en Database → Extensions, active **pg_cron** y ejecute:
   ```sql
   select cron.schedule('egtr-limpieza', '30 2 * * *', 'select public.limpieza()');
   ```
5. Abra `https://SU_CUENTA.github.io/eg-tiempo-real/admin.html` y dé de alta las **gasolineras** y los **barrios**. Lo más fiable es ir a cada sitio con el móvil y pulsar «Usar mi ubicación».

### C bis. Registro de usuarios (v2.4)

Desde la v2.4, para usar la app hay que registrarse (nombre, apellidos, teléfono, ciudad, correo y contraseña). Sin sesión iniciada no se ve el mapa ni los informes. Los demás usuarios ven los reportes sin nombre; solo los moderadores ven quién los hizo (en `admin.html`, pestañas Reportes y Usuarios).

En Supabase → **Authentication**:
1. **Sign In / Providers → Email**: activado, con **Confirm email** activado.
2. **URL Configuration**:
   - **Site URL**: `https://SU_CUENTA.github.io/eg-tiempo-real/`
   - **Redirect URLs**: añada esa misma dirección y `http://localhost:8097/`
3. **Emails → SMTP Settings**: el servidor de correo de prueba de Supabase solo envía unos pocos correos por hora. Para usuarios reales, configure un servidor SMTP propio (el del INSESO, Brevo, etc.).
4. **Emails → Templates**: traduzca al español «Confirm signup» y «Reset password».

### C ter. Novedades de la v2.5

**Consulta libre, cuenta para participar.** El mapa, los avisos oficiales y los informes se ven sin cuenta. Hace falta cuenta para reportar, votar, denunciar, guardar lugares y recibir respuestas. El registro pide solo nombre y teléfono (los apellidos son opcionales y la ciudad se deduce del GPS).

**Registro con el teléfono (código por SMS o WhatsApp).**
1. Supabase → Authentication → Sign In / Providers → **Phone**: actívelo y elija un proveedor (Twilio, MessageBird, Vonage o Textlocal). Para WhatsApp hace falta Twilio con WhatsApp habilitado.
2. En `config.js` ponga `AUTH_TELEFONO: true`.
3. Cada código tiene coste por mensaje. Negocie tarifas con el proveedor, o un acuerdo con GETESA/MUNI.

**Organismos oficiales verificados** (SEGESA, Policía, Protección Civil, distribuidoras…):
1. Pida a la persona responsable de cada organismo que se registre en la app.
2. En `admin.html` → **Organismos oficiales**: cree el organismo y asigne a esa persona por su correo.
3. Desde ese momento verá en su menú **Publicar aviso oficial** y podrá responder a los reportes (Recibido / En curso / Resuelto). «Resuelto» cierra el reporte. Quienes reportaron reciben la respuesta en la campana de notificaciones.

**Gasolineras.** En `admin.html` → Gasolineras y barrios, añada cada estación con su horario. En el mapa aparecen con su estado: verde con combustible, marrón sin combustible y gris sin datos recientes.

**Moderación.** Pestañas **Denuncias** (con 5 denuncias un reporte se oculta hasta su revisión; compromiso público: revisar en menos de 24 h) e **Indicadores** (usuarios activos, reportes, tiempo hasta la primera confirmación y porcentaje de reportes falsos).

**Ayuda por voz en fang y bubi.** Grabe los audios indicados en `audio/LEEME.txt`.

**Cartel con código QR.** Abra `cartel.html` (también se enlaza desde `admin.html`), compruebe la dirección e imprímalo en A4 para gasolineras, mercados y paradas de taxi. Conviene poner la dirección pública en `config.js → APP_URL`.

**Páginas a completar antes del lanzamiento:** `acerca.html` y `privacidad.html` (responsable del servicio y contacto).

## D. Funciones del servidor (avisos push y SMS)

Requisito: Node.js instalado. Ejecute en PowerShell:

```powershell
cd D:\eg-tiempo-real
npx supabase login
npx supabase link --project-ref SU_REF_DE_PROYECTO

# Claves para los avisos push (copie la pública en config.js > VAPID_PUBLIC_KEY)
npx web-push generate-vapid-keys

npx supabase secrets set VAPID_PUBLIC_KEY=... VAPID_PRIVATE_KEY=... VAPID_CONTACT=mailto:su_correo@dominio WEBHOOK_SECRET=una_clave_larga
npx supabase secrets set SMS_SECRET=otra_clave_larga SMS_SALT=otra_clave_distinta

npx supabase functions deploy notificar
npx supabase functions deploy sms-entrante --no-verify-jwt
```

- **Avisos push**: en Database → Webhooks → Create, elija la tabla `reports`, los eventos INSERT y UPDATE, y el tipo «Supabase Edge Functions» → `notificar`. Añada la cabecera `x-egtr-secret` con el valor de `WEBHOOK_SECRET`.
- **USSD** (teléfonos sin datos): `npx supabase secrets set USSD_SECRET=una_clave` y `npx supabase functions deploy ussd --no-verify-jwt`. El operador debe dirigir el código USSD acordado (p. ej. `*123#`) a `https://SU_REF.supabase.co/functions/v1/ussd?key=USSD_SECRET`. Menú: 1 Ver mi ciudad · 2 Reportar (solo teléfonos registrados; la ubicación es la del barrio elegido).
- **Avisos oficiales por push**: cree un segundo webhook en la tabla `avisos`, evento INSERT → función `notificar`, con la misma cabecera `x-egtr-secret`.
- **SMS**: el operador (GETESA / MUNI) o una pasarela SMS debe reenviar cada SMS recibido en el número acordado a
  `https://SU_REF.supabase.co/functions/v1/sms-entrante?key=SMS_SECRET`
  con JSON `{"from":"+240…","text":"…"}`. Después escriba ese número en `config.js > SMS_NUMERO`. El número del ciudadano no se guarda: se convierte en un código irreversible.
- En iPhone, las notificaciones push solo funcionan si la app se ha añadido a la pantalla de inicio (iOS 16.4 o posterior).

## E. Mapas (obligatorio antes de publicar)

Los servidores públicos de OpenStreetMap bloquean `localhost` y no permiten el uso intensivo por apps distribuidas al público; muestran «Access blocked». La app usa **CARTO**:

1. Pida la clave gratuita en https://carto.com/basemaps/apikey/ (no necesita cuenta; llega por correo).
2. Péguela en `config.js` → `CARTO_KEY: "su_clave"`.
3. Uso gratuito según CARTO: hasta 5 millones de teselas al mes en uso no comercial y 1 millón en uso comercial. Si se supera, contrate un plan o use un servidor de mapas propio (`TILE_URL`).

La descarga de la ciudad para uso sin conexión (`DESCARGA_MAPAS`) solo debe activarse si su proveedor lo permite. El mapa ya visto queda guardado igualmente.

## F. App Android (APK / Play Store)

Requisitos: Node.js y Android Studio.

```powershell
cd D:\eg-tiempo-real\android-app
npm install
npm run copiar
npx cap add android
node permisos-android.mjs
npx cap sync android
npx cap open android
```
En Android Studio, use **Build → Generate Signed App Bundle / APK**.

Cada vez que cambie la app web, regenere la app Android:
```powershell
cd D:\eg-tiempo-real\android-app
npm run sync
```
Después vuelva a generar el APK en Android Studio.

## G. Actualizaciones futuras

1. Sustituya los archivos y conserve su `config.js`.
2. En `sw.js`, suba la versión (`const V = 'egtr-v3';`) y en `config.js` cambie `VERSION`.
3. Ejecute:
```powershell
cd D:\eg-tiempo-real
git add .
git commit -m "EG Tiempo Real v3"
git push
```
4. Si cambió `supabase.sql`, ejecútelo de nuevo en Supabase. Si cambiaron las funciones, ejecute `npx supabase functions deploy notificar` y `npx supabase functions deploy sms-entrante --no-verify-jwt`.

## Pendiente de su parte (no técnico)

- Validar con un jurista la publicación de controles en vía y la política de privacidad, y completar el contacto en `privacidad.html`.
- Confirmar los teléfonos de emergencia oficiales en `config.js`.
- Negociar con el operador el número corto para SMS.
- Explorar acuerdos con SEGESA, el Ministerio y las distribuidoras de combustible para compartirles los datos abiertos.

## Fases 2 y 3: plan de lanzamiento (no técnico)

**Fase 2 · Acuerdos institucionales (4–8 semanas)**
- **SEGESA**: cuenta oficial para avisos de cortes programados y respuesta a los apagones reportados.
- **Policía Nacional y Protección Civil**: cuenta oficial, avisos de seguridad y de lluvias, y validación jurídica de los reportes de controles en vía.
- **Distribuidoras de combustible**: cuentas oficiales y alta de todas sus estaciones con horario.
- **GETESA y MUNI**: navegación gratuita (*zero-rating*) para el dominio de la app, número corto para SMS, código USSD y tarifas para los códigos de acceso.
- **Revisión jurídica**: política de privacidad, condiciones de uso y protección de datos.

**Fase 3 · Piloto y lanzamiento**
- **Piloto en Malabo (4–6 semanas)** con unos 200 usuarios iniciales: taxistas, mototaxistas, comerciantes de mercado y personal de gasolineras.
- **Objetivos del piloto** (pestaña Indicadores del panel): 200 usuarios activos por semana, primera confirmación en menos de 15 minutos de mediana, menos del 10 % de reportes falsos y respuesta oficial a la mayoría de los apagones confirmados.
- **Publicación** en Play Store (apartado F) y como app web en la dirección pública.
- **Campaña**: radio y TVGE, redes sociales, carteles con QR (`cartel.html`) en gasolineras, mercados y paradas, y el botón «Invitar por WhatsApp» de la app.
- **Ampliación** a Bata y al resto de ciudades cuando se cumplan los objetivos del piloto.

## v2.8 — Lugares identificables y búsqueda
- Capa **Lugares** (chip en la barra de filtros): hospitales, farmacias, policía, bomberos, bancos y cajeros, mercados, escuelas, iglesias y mezquitas, administración, embajadas, correos, aeropuerto, puerto, hoteles, lugares de interés, restaurantes, estadios y parques.
- Datos de OpenStreetMap (API Overpass), descargados por ciudad y guardados 7 días en el teléfono. Los nombres aparecen a partir del zoom 16.
- Botón de **búsqueda** (lupa): busca lugares, gasolineras y ciudades, ordenados por distancia.
- Cada reporte indica «Cerca de …» (lugar con nombre a menos de 200 m).
- Para completar lugares que falten, basta con añadirlos en openstreetmap.org: aparecerán en la app al refrescar la caché.

## H. App nativa para teléfonos y tabletas (v3.0, carpeta `app-movil`)
La app nativa es la misma app web empaquetada con Capacitor 9, con GPS nativo, notificaciones nativas, vibración,
botón «Atrás», enlaces que abren la app, Leaflet y Supabase incluidos (abre sin conexión) y diseño adaptado a tabletas.

### H.1 Android: compilación automática en GitHub (sin instalar nada en su PC)
1. Publique los cambios (`git push`). GitHub compila la app sola (pestaña **Actions → App móvil (Android)**, unos 10 minutos).
2. El APK queda en **Releases** y siempre en esta dirección (es la de `APK_URL` en config.js):
   `https://github.com/egtiemporeal/egtiemporeal.github.io/releases/latest/download/EG-Tiempo-Real.apk`
3. En el teléfono: abra ese enlace, descargue e instale (Android pedirá permitir «instalar apps de origen desconocido»).
Sin clave de firma la versión es de PRUEBA: no la distribuya; cada compilación obliga a desinstalar la anterior.

### H.2 Clave de firma (una sola vez, antes de distribuir)
En PowerShell (necesita Java: `winget install EclipseAdoptium.Temurin.21.JDK`, y abrir una ventana nueva):
```powershell
cd D:\
keytool -genkeypair -v -keystore egtr.jks -alias egtr -keyalg RSA -keysize 2048 -validity 10000
[Convert]::ToBase64String([IO.File]::ReadAllBytes("D:\egtr.jks")) | Set-Clipboard
```
En GitHub → Settings → Secrets and variables → Actions → New repository secret, cree:
`EGTR_KEYSTORE_BASE64` (pegue el portapapeles), `EGTR_KEYSTORE_PASSWORD`, `EGTR_KEY_ALIAS` (= egtr), `EGTR_KEY_PASSWORD`.
GUARDE egtr.jks y sus contraseñas fuera del repositorio y con copia: sin ellos no podrá actualizar la app nunca más.
Con la clave, cada compilación también genera `EG-Tiempo-Real.aab` (para Google Play) y `.well-known/assetlinks.json`
(los enlaces https://egtiemporeal.github.io/?rep=… se abren directamente en la app).

### H.3 Notificaciones nativas (Firebase, gratuito)
1. https://console.firebase.google.com → Crear proyecto «EG Tiempo Real» → Añadir app Android, paquete `gq.egtiemporeal.app`.
2. Descargue `google-services.json` y pegue su contenido en el secreto de GitHub `GOOGLE_SERVICES_JSON`.
3. Firebase → Configuración del proyecto → Cuentas de servicio → Generar nueva clave privada (JSON).
   Supabase → Edge Functions → Secrets: `FCM_SERVICE_ACCOUNT` = contenido completo de ese JSON. Vuelva a desplegar `notificar`.
4. En config.js: `PUSH_NATIVO: true,` y publique.

### H.4 Google Play
Cuenta de desarrollador (pago único de 25 USD) → Crear app → subir `EG-Tiempo-Real.aab` de Releases.
Cuando esté publicada, ponga su enlace en `PLAY_URL` de config.js: la web lo ofrecerá en lugar del APK.

### H.5 iPhone y iPad (compilación automática en GitHub, sin Mac)
Cada `git push` lanza también **Actions → App móvil (iOS)** en un servidor macOS de GitHub.
- **Sin claves de Apple:** compila para el simulador (comprueba que la app está bien) y deja `EG-Tiempo-Real-iOS-simulador.zip`.
- **Con claves de Apple:** firma la app y la **sube a TestFlight** (pruebas en iPhone/iPad reales) para publicarla después en el App Store.

Pasos (una sola vez):
1. Cuenta **Apple Developer** (99 USD/año): https://developer.apple.com/programs/ — a nombre de una persona o de una entidad (esta última requiere número D-U-N-S).
2. **Team ID**: developer.apple.com → Account → Membership details. Guárdelo como secreto `APPLE_TEAM_ID`.
3. **App Store Connect → Apps → +  Nueva app**: plataforma iOS, nombre «EG Tiempo Real», idioma Español, identificador de paquete `gq.egtiemporeal.app`
   (si no aparece en la lista, créelo en developer.apple.com → Identifiers con ese mismo identificador y la capacidad «Push Notifications»).
4. **App Store Connect → Usuarios y acceso → Integraciones → Claves de API de App Store Connect → Generar** (acceso «App Manager»).
   Descargue el archivo `AuthKey_XXXX.p8` (solo se puede descargar una vez) y cree los secretos
   `APPSTORE_KEY_ID` (Key ID), `APPSTORE_ISSUER_ID` (Issuer ID) y `APPSTORE_KEY_P8` (contenido completo del .p8).
5. Vuelva a lanzar **Actions → App móvil (iOS) → Run workflow**. En unos minutos la versión aparece en **TestFlight**:
   invite a los probadores por correo; instalan la app «TestFlight» y desde ella EG Tiempo Real.
6. Para publicar: App Store Connect → la app → capturas de pantalla, descripción, política de privacidad
   (`https://egtiemporeal.github.io/privacidad.html`), categoría «Noticias» o «Utilidades» → enviar a revisión.

Notificaciones en iPhone: Firebase → Configuración del proyecto → Añadir app **iOS** (`gq.egtiemporeal.app`) → descargue
`GoogleService-Info.plist` y pegue su contenido en el secreto `GOOGLE_SERVICE_INFO_PLIST`. En la misma configuración,
pestaña **Cloud Messaging → Configuración de apps de Apple**, suba una **clave APNs** (developer.apple.com → Keys → +, marque
«Apple Push Notifications service», descargue el .p8 e indique su Key ID y su Team ID).
La app usa `@capacitor-firebase/messaging` en Android e iOS: el mismo servidor («notificar») envía a los dos.

### H.6 Compilar en su PC (opcional)
Con Node 24, JDK 21 y Android Studio: `cd app-movil`, `npm install`, `npm run android`, `npm run abrir-android`.

## v3.1 — Localidad, barrio o zona en cada reporte
- Al reportar aparece el campo opcional «Localidad, barrio o zona». Las coordenadas se siguen registrando automáticamente.
- Sugerencias con un toque: las zonas que el usuario ya escribió cerca y los barrios y localidades de OpenStreetMap.
  Si ya reportó desde el mismo sitio (a menos de 400 m), se le propone la misma zona.
- Escribir en el campo pausa la cuenta atrás, igual que el detalle.
- Base de datos: columnas `reports.zona` y `report_authors.zona`. Si no hay un barrio registrado a menos de 1,5 km,
  el barrio del reporte es la zona indicada (así cuenta en las estadísticas por barrio). Vuelva a ejecutar supabase.sql.
- SMS de respaldo: la zona se envía al final tras « @» (ej.: `EGTR apagon 3.75 8.78 @Ela Nguema`).

## v3.2 — Todas las categorías y buzón de sugerencias
- 19 tipos de reporte en 3 grupos + «Otro»: Seguridad y tráfico (control, robo, incendio, accidente, vía cortada, bache/obra),
  Servicios básicos (apagón, volvió la luz, sin red móvil/internet, corte de agua, volvió el agua, semáforo averiado),
  Combustible, dinero y ciudad (gasolinera con/sin combustible, farmacia de guardia, cajero con/sin dinero, basura) y Otro incidente.
- «Otro incidente» exige una descripción y no se fusiona con otros reportes.
- Cierres automáticos nuevos: «Volvió el agua» cierra cortes de agua a 600 m; cajero con/sin dinero se anulan entre sí (80 m).
- Buzón «💡 Sugerir una mejora» (menú): con o sin cuenta, máx. 5 al día por dispositivo; todos ven las propuestas y pueden apoyarlas;
  los moderadores responden desde admin.html → Sugerencias (quien tenga cuenta recibe la respuesta como notificación).
- Vuelva a ejecutar supabase.sql y a desplegar las funciones notificar y sms-entrante.

## v3.3 — Más tiempo antes del envío automático
- La cuenta atrás pasa de 6 a 30 segundos por defecto (`CUENTA_ATRAS` en config.js).
- Cada usuario puede elegir en el menú «Envío del reporte»: 15, 30 o 60 segundos, o «Solo al pulsar Enviar ya».
- Tocar el campo de zona o el detalle sigue pausando la cuenta atrás.

## v4.0 — Funciones para toda la población
1. **Foto y nota de voz** en cada reporte (opcionales). La foto se reduce y se re-codifica en el teléfono (se eliminan los datos
   EXIF, incluida la posición GPS del archivo). La nota de voz dura como máximo 60 s y sustituye al texto en «Otro incidente».
   Se guardan en el depósito privado `medios` de Supabase Storage (lo crea supabase.sql) y **no se publican hasta que un moderador
   las aprueba** en admin.html → «Fotos y audios». Rechace caras reconocibles, matrículas, heridos o datos personales.
2. **Farmacias de guardia y cortes programados**: las cuentas oficiales eligen en «Publicar aviso oficial» el tipo
   «Farmacia de guardia» (se elige la farmacia del mapa y se añade su teléfono) o «Corte programado» (luz, agua o red, con fecha y hora).
   Los ciudadanos los ven en el menú → «💊 Farmacias de guardia y cortes» y en el mapa. Los cortes generan aviso push.
3. **Resumen diario** de la ciudad por SMS o WhatsApp a la hora elegida (menú → Resumen diario) y botón gratuito
   «Compartir el resumen de hoy por WhatsApp». Configuración del envío automático en el apartado I.
4. **Proponer un lugar** (gasolinera, barrio, farmacia o punto de referencia): «Estoy aquí» o «Elegir en el mapa».
   Se aprueba en admin.html → «Propuestas de lugares» y aparece en el mapa, en la búsqueda y en las sugerencias de zona.
5. **Necesito ayuda** (botón de emergencias): envía la ubicación por SMS o WhatsApp a hasta 3 contactos de confianza,
   guardados solo en el teléfono. No avisa a la policía.

## I. Resumen diario automático (Twilio + pg_cron)
1. Supabase → Edge Functions → Create function `resumen-diario` → pegue `supabase/functions/resumen-diario/index.ts` → Deploy.
   En sus ajustes, desactive «Enforce JWT verification» (la protege la cabecera secreta).
2. Edge Functions → Secrets: `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `TWILIO_MESSAGING_SERVICE_SID`, `APP_URL`
   (y `WEBHOOK_SECRET` si aún no existe). Para WhatsApp: `TWILIO_WHATSAPP_FROM` (requiere remitente y plantilla aprobados por Meta).
3. Database → Extensions: active `pg_cron` y `pg_net`. En SQL Editor (cambie SU_REF y SU_SECRETO):
```sql
select cron.schedule('egtr-resumen', '2 * * * *', $$
  select net.http_post(url := 'https://SU_REF.supabase.co/functions/v1/resumen-diario',
    headers := jsonb_build_object('Content-Type','application/json','x-egtr-secret','SU_SECRETO'), body := '{}'::jsonb)
$$);
```
Cada SMS tiene coste en Twilio: vigile el saldo. Sin Twilio, el botón «Compartir por WhatsApp» funciona gratis.

## v4.5 — Ubicación lo más precisa posible
- Mientras el usuario confirma el reporte, la app se queda con la **mejor señal GPS** que recibe (si mejora de ±120 m a ±9 m, se usa la de ±9 m)
  y muestra la calidad: excelente (≤20 m), buena (≤50 m), aceptable (≤150 m) o baja, con la invitación a usar «Ajustar punto».
- **Calle más cercana** (OpenStreetMap, a menos de 90 m) y **localidad** (ciudad, pueblo o aldea más cercana de todo el país) automáticas;
  el **barrio** más cercano se propone como primera sugerencia de zona.
- Se guardan en `reports.calle` y `reports.localidad` y se muestran en el mapa, la lista, los informes y el panel (con la precisión GPS).
- Vuelva a ejecutar supabase.sql antes de publicar.
