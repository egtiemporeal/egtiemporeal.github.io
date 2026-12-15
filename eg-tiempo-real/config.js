// =====================================================================
// EG Tiempo Real · configuración (v2)
// Conserve este archivo al actualizar: es lo único que personaliza usted.
// =====================================================================
window.EGTR_CONFIG = {
  // --- Base de datos (Supabase > Project Settings > API) ---
  // Si quedan vacíos, la app funciona en MODO DEMO (datos solo en el dispositivo).
  SUPABASE_URL: "",
  SUPABASE_ANON_KEY: "",

  // --- Avisos en segundo plano (push). Clave pública VAPID; ver README, apartado «Avisos». ---
  VAPID_PUBLIC_KEY: "",

  // --- Respaldo por SMS cuando no hay datos móviles ---
  // Número corto o largo acordado con el operador (GETESA / MUNI). Vacío = botón SMS oculto.
  SMS_NUMERO: "",

  // --- Mapas ---
  // Las teselas públicas de OpenStreetMap NO permiten descargas masivas para uso sin conexión.
  // Para activar «Descargar mapa de mi ciudad», use un proveedor que lo permita (servidor propio,
  // MapTiler, Stadia, etc.), ponga aquí su URL y cambie DESCARGA_MAPAS a true.
  TILE_URL: "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
  TILE_ATRIBUCION: "© OpenStreetMap",
  DESCARGA_MAPAS: false,

  // --- Teléfonos de emergencia ---
  // Tomados de la guía de viaje de GOV.UK: VERIFÍQUELOS con fuentes oficiales nacionales.
  EMERGENCIAS: [
    { n: "Policía", t: "666 404040" },
    { n: "Policía", t: "666 303030" },
    { n: "Ambulancia", t: "3101" }
  ],

  VERSION: "2.0"
};
