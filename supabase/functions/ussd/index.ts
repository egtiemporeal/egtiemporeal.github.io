// EG Tiempo Real · Menú USSD (Supabase Edge Function), para teléfonos sin datos móviles
//
// Formato compatible con las pasarelas USSD habituales (estilo Africa's Talking):
//   POST (formulario) sessionId, serviceCode, phoneNumber, text   (text = opciones separadas por «*», p. ej. "2*4*1*3")
//   Respuesta en texto plano: «CON …» continúa el menú · «END …» termina la sesión.
// Llamada: https://<proyecto>.supabase.co/functions/v1/ussd?key=<USSD_SECRET>   (desplegar con --no-verify-jwt)
// Variables (Secrets): USSD_SECRET
//
// Menú:  1 Ver mi ciudad  ->  ciudad  ->  resumen de lo activo
//        2 Reportar       ->  tipo  ->  ciudad  ->  barrio (si hay barrios dados de alta)  ->  enviado
// Para reportar, el teléfono debe estar registrado en la app.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CATS: [string, string][] = [["apagon","Apagón"],["luz","Volvió la luz"],["agua","Corte de agua"],["gas_si","Gasolinera con combustible"],
  ["gas_no","Gasolinera sin combustible"],["policia","Control en vía"],["robo","Robo / asalto"],["accidente","Accidente"],["via","Vía cortada"]];
const CITIES: [string, number, number][] = [["Malabo",3.7504,8.7832],["Bata",1.8639,9.7658],["Ebebiyin",2.1511,11.3353],["Mongomo",1.6274,11.3164],
  ["Evinayong",1.4367,10.5672],["Ciudad de la Paz",1.594,10.82],["Luba",3.4568,8.5547],["Baney",3.704,8.91],["Annobón",-1.407,5.632]];
const CITY_DB: Record<string, string> = { "Annobón": "San Antonio de Palé" };

const txt = (b: string) => new Response(b, { headers: { "content-type": "text/plain; charset=utf-8" } });
const list = (items: string[]) => items.map((x, i) => `${i + 1} ${x}`).join("\n");

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const secret = Deno.env.get("USSD_SECRET");
  if (!secret || url.searchParams.get("key") !== secret) return new Response("No autorizado", { status: 401 });
  const f = await req.formData();
  const phone = String(f.get("phoneNumber") ?? ""), text = String(f.get("text") ?? "");
  const p = text === "" ? [] : text.split("*");
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  if (p.length === 0) return txt("CON EG Tiempo Real\n1 Ver mi ciudad\n2 Reportar");

  // ---- 1. Consultar ----
  if (p[0] === "1") {
    if (p.length === 1) return txt("CON Elija ciudad:\n" + list(CITIES.map(c => c[0])));
    const c = CITIES[+p[1] - 1]; if (!c) return txt("END Opción no válida.");
    const { data } = await sb.rpc("resumen_ciudad", { p_ciudad: CITY_DB[c[0]] ?? c[0] });
    const rows = (data ?? []) as { category: string; n: number }[];
    if (!rows.length) return txt(`END ${c[0]}: sin incidencias reportadas ahora.`);
    return txt(`END ${c[0]} ahora:\n` + rows.map(r => `${CATS.find(x => x[0] === r.category)?.[1] ?? r.category}: ${r.n}`).join("\n"));
  }

  // ---- 2. Reportar ----
  if (p[0] === "2") {
    const { data: uid } = await sb.rpc("usuario_por_telefono", { p_tel: phone });
    if (!uid) return txt("END Su número no está registrado. Regístrese en la app EG Tiempo Real con este teléfono para reportar.");
    if (p.length === 1) return txt("CON ¿Qué ocurre?\n" + list(CATS.map(c => c[1])));
    const cat = CATS[+p[1] - 1]; if (!cat) return txt("END Opción no válida.");
    if (p.length === 2) return txt("CON ¿En qué ciudad?\n" + list(CITIES.map(c => c[0])));
    const c = CITIES[+p[2] - 1]; if (!c) return txt("END Opción no válida.");
    const ciudad = CITY_DB[c[0]] ?? c[0];
    const { data: barrios } = await sb.from("lugares").select("nombre,lat,lng").eq("tipo", "barrio").eq("ciudad", ciudad).eq("activo", true).order("nombre").limit(8);
    let lat = c[1], lng = c[2];
    if ((barrios ?? []).length) {
      if (p.length === 3) return txt("CON ¿En qué barrio?\n" + list(barrios!.map(b => b.nombre)) + "\n0 Otro / no sé");
      const b = barrios![+p[3] - 1]; if (b) { lat = b.lat; lng = b.lng; }
    }
    const { error } = await sb.rpc("enviar_reporte", { p_category: cat[0], p_lat: lat, p_lng: lng, p_lat_inf: lat, p_lng_inf: lng,
      p_accuracy: null, p_city: ciudad, p_note: "Reporte por USSD (ubicación aproximada)", p_device: uid, p_extra: {}, p_canal: "ussd" });
    if (error) return txt(`END No se pudo enviar: ${error.message.slice(0, 80)}`);
    return txt(`END Gracias. Reporte de ${cat[1].toLowerCase()} en ${c[0]} enviado.`);
  }
  return txt("END Opción no válida.");
});
