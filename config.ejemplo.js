// =====================================================================
// EG Tiempo Real · configuración (v2)
// Conserve este archivo al actualizar: es lo único que personaliza usted.
// =====================================================================
window.EGTR_CONFIG = {
  // --- Base de datos (Supabase > Project Settings > API) ---
  // Si quedan vacíos, la app funciona en MODO DEMO (datos solo en el dispositivo).
  SUPABASE_URL: "",
  SUPABASE_ANON_KEY: "",

  // --- Dirección pública de la app (para el cartel con código QR y los enlaces compartidos) ---
  APP_URL: "https://egtiemporeal.github.io/",

  // --- Registro con teléfono (código por SMS o WhatsApp) ---
  // Póngalo en true cuando haya configurado un proveedor de SMS/WhatsApp en Supabase (ver README, apartado «C ter»).
  AUTH_TELEFONO: false,

  // --- Avisos en segundo plano (push). Clave pública VAPID; ver README, apartado «Avisos». ---
  VAPID_PUBLIC_KEY: "",

  // --- Respaldo por SMS cuando no hay datos móviles ---
  // Número corto o largo acordado con el operador (GETESA / MUNI). Vacío = botón SMS oculto.
  SMS_NUMERO: "",

  // --- Mapas ---
  // Los servidores públicos de OpenStreetMap BLOQUEAN «localhost» y las apps de uso intensivo («Access blocked»).
  // Use CARTO: clave gratuita en https://carto.com/basemaps/apikey/ (sin cuenta; se recibe por correo).
  CARTO_KEY: "",
  // Opcional: otro proveedor (servidor propio, MapTiler, Stadia…). Vacío = CARTO si hay clave; si no, OpenStreetMap.
  TILE_URL: "",
  TILE_ATRIBUCION: "",
  // Descarga de la ciudad para uso sin conexión: actívela solo si su proveedor lo permite.
  DESCARGA_MAPAS: false,

  // --- App nativa (carpeta app-movil) ---
  // true cuando haya configurado Firebase (google-services.json) y el secreto FCM_SERVICE_ACCOUNT en Supabase (README, apartado H).
  PUSH_NATIVO: false,
  // Enlace de descarga del APK que se muestra en la web a quien usa Android. Vacío = no se muestra.
  APK_URL: "https://github.com/egtiemporeal/egtiemporeal.github.io/releases/latest/download/EG-Tiempo-Real.apk",
  // Cuando la app esté en Google Play, ponga aquí su enlace (tiene prioridad sobre el APK).
  PLAY_URL: "",

  // --- Segundos antes de que un reporte se envíe solo (cada usuario puede cambiarlo en el menú). 0 = solo al pulsar «Enviar ya». ---
  CUENTA_ATRAS: 30,

  // --- Teléfonos de emergencia ---
  // Tomados de la guía de viaje de GOV.UK: VERIFÍQUELOS con fuentes oficiales nacionales.
  EMERGENCIAS: [
    { n: "Policía", t: "666 404040" },
    { n: "Policía", t: "666 303030" },
    { n: "Ambulancia", t: "3101" }
  ],

  VERSION: "4.0.1"
};
