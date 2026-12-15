# EG Tiempo Real · versión 2.2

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
