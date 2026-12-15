# EG Tiempo Real

App web instalable (PWA) para que la ciudadanía reporte en tiempo real, con un solo toque y la ubicación GPS del informante: presencia policial, gasolineras con o sin combustible, apagones, vuelta de la luz, robos, accidentes, vías cortadas y cortes de agua, en todas las ciudades de Guinea Ecuatorial.

## Diseño en una línea
Abrir → pulsar **Reportar** → tocar un icono. Nada más. El GPS se activa al abrir la app, así que el reporte sale en 2 toques y unos 3 segundos, con 5 s para **Deshacer**.

## Funciones
- Mapa (OpenStreetMap) centrado en la posición del usuario; ciudad detectada automáticamente.
- 9 categorías con color e icono propios; filtros por categoría.
- Cada reporte guarda latitud, longitud, precisión GPS, ciudad, hora y una nota opcional (140 caracteres).
- Caducidad automática por tipo: policía 2 h, accidente 3 h, luz 3 h, combustible 6 h, apagón/agua/vía 12 h, robo 24 h.
- Validación comunitaria: «Sigue ahí» alarga la vigencia 1 h; con 3 «Ya no» netos el reporte desaparece.
- Lista «Cerca de usted» ordenada por distancia.
- Funciona con mala conexión: los reportes se guardan y se envían cuando vuelve la red; el mapa ya visto queda en caché.
- Botón de emergencias con teléfonos configurables en `config.js`.
- Anonimato: no hay registro. El identificador aleatorio del dispositivo se guarda en una tabla privada solo para limitar abusos (máx. 10 reportes/hora) y nunca se publica.
- Rechaza reportes fuera del territorio nacional o con GPS de más de 500 m de error.

## Archivos
| Archivo | Uso |
|---|---|
| index.html | La app completa |
| config.js | URL y clave de Supabase, teléfonos de emergencia |
| supabase.sql | Tablas, seguridad, funciones y tiempo real |
| sw.js, manifest.webmanifest, icon* | Instalación en el móvil y modo sin conexión |

## Puesta en marcha

### 1. Probar en su PC (modo demo, sin servidor)
```powershell
cd D:\eg-tiempo-real
python -m http.server 8080
```
Abra http://localhost:8080 . El navegador solo da el GPS en `localhost` o en HTTPS.

### 2. Base de datos (Supabase)
1. Cree un proyecto en supabase.com.
2. SQL Editor → New query → pegue `supabase.sql` → **Run**.
3. Project Settings → API: copie *Project URL* y la clave *anon public* en `config.js`.

### 3. Publicar en GitHub Pages (HTTPS gratis)
```powershell
cd D:\eg-tiempo-real
git init
git add .
git commit -m "EG Tiempo Real v1"
git branch -M main
git remote add origin https://github.com/SU_CUENTA/eg-tiempo-real.git
git push -u origin main
```
En GitHub: Settings → Pages → Branch `main` / root → Save. Dirección: `https://SU_CUENTA.github.io/eg-tiempo-real/`.
En el móvil: abrir la dirección → menú del navegador → **Añadir a pantalla de inicio**.

### Actualizar a una nueva versión
1. Sustituya los archivos en `D:\eg-tiempo-real` (conserve su `config.js`).
2. En `sw.js` suba la versión: `const V = 'egtr-v2';`
3. Publique:
```powershell
cd D:\eg-tiempo-real
git add .
git commit -m "EG Tiempo Real v2"
git push
```
4. Si cambió `supabase.sql`, ejecútelo de nuevo en el SQL Editor (es re-ejecutable).

## Siguientes pasos recomendados
- Panel de moderación (ocultar reportes falsos, ver mapas de calor por barrio).
- Nombres de barrios: cargar polígonos de barrios de Malabo y Bata para mostrar «Apagón en Ela Nguema» en vez de solo la ciudad.
- Notificaciones push por zona («apagón a 500 m de su casa»).
- App nativa (Capacitor) para Play Store / App Store reutilizando este mismo código.
- Consulta jurídica previa sobre la publicación de controles policiales y la protección de datos de ubicación.
