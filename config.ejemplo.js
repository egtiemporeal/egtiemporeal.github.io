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
  APP_URL: "https://joseeko2006.github.io/eg-tiempo-real/",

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

  // --- Teléfonos de emergencia ---
  // Tomados de la guía de viaje de GOV.UK: VERIFÍQUELOS con fuentes oficiales nacionales.
  EMERGENCIAS: [
    { n: "Policía", t: "666 404040" },
    { n: "Policía", t: "666 303030" },
    { n: "Ambulancia", t: "3101" }
  ],

  VERSION: "2.8"
};
