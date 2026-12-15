// EG Tiempo Real — configuración
// 1) Cree un proyecto en https://supabase.com, ejecute supabase.sql y pegue aquí la URL y la clave "anon".
// 2) Si los dos campos quedan vacíos, la app funciona en MODO DEMO (datos solo en este dispositivo).
window.EGTR_CONFIG = {
  SUPABASE_URL: "",
  SUPABASE_ANON_KEY: "",

  // Teléfonos que se muestran en el botón "Emergencias".
  // Valores tomados de la guía de viaje del Gobierno británico (GOV.UK): VERIFÍQUELOS con fuentes oficiales nacionales.
  EMERGENCIAS: [
    { n: "Policía", t: "666 404040" },
    { n: "Policía", t: "666 303030" },
    { n: "Ambulancia", t: "3101" }
  ]
};
