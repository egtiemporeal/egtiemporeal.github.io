// =====================================================================
// EG Tiempo Real · configuración (v2)
// Conserve este archivo al actualizar: es lo único que personaliza usted.
// =====================================================================
window.EGTR_CONFIG = {
  // --- Base de datos (Supabase > Project Settings > API) ---
  // Si quedan vacíos, la app funciona en MODO DEMO (datos solo en el dispositivo).
  SUPABASE_URL: "https://hhqkptkdsjhmjejjiaws.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_YkZk4Ip5PwOJGoOrcChNYw_R3oEVHjT",

  // --- Avisos en segundo plano (push). Clave pública VAPID; ver README, apartado «Avisos». ---
  VAPID_PUBLIC_KEY: "sb_publishable_YkZk4Ip5PwOJGoOrcChNYw_R3oEVHjT",

  // --- Respaldo por SMS cuando no hay datos móviles ---
  // Número corto o largo acordado con el operador (GETESA / MUNI). Vacío = botón SMS oculto.
  SMS_NUMERO: "",

  // --- Mapas ---
  // Los servidores públicos de OpenStreetMap BLOQUEAN «localhost» y las apps de uso intensivo («Access blocked»).
  // Use CARTO: clave gratuita en https://carto.com/basemaps/apikey/ (sin cuenta; se recibe por correo).
  CARTO_KEY: "cb1_5qsz_1_4d83c39b26c5ac5d87c7c401",
  // Opcional: otro proveedor (servidor propio, MapTiler, Stadia…). Vacío = CARTO si hay clave; si no, OpenStreetMap.
  TILE_URL: "",
  TILE_ATRIBUCION: "",
  // Descarga de la ciudad para uso sin conexión: actívela solo si su proveedor lo permite.
  DESCARGA_MAPAS: false,

  // --- Teléfonos de emergencia ---
  // Tomados de la guía de viaje de GOV.UK: VERIFÍQUELOS con fuentes oficiales nacionales.
  EMERGENCIAS: [
    { n: "Policía", t: "666 404040" },
    { n: "Policía", t: "666 303030" },
    { n: "Ambulancia", t: "3101" }
  ],
  AUTH_TELEFONO: true,
  APP_URL: "https://egtiemporeal.github.io/",
  PUSH_NATIVO: false,
  APK_URL: "https://github.com/egtiemporeal/egtiemporeal.github.io/releases/latest/download/EG-Tiempo-Real.apk",
  PLAY_URL: "",
  VERSION: "4.0.1"
};



