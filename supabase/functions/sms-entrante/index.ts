// EG Tiempo Real · Recepción de reportes por SMS (Supabase Edge Function)
//
// El operador (o una pasarela SMS) llama a esta función con cada SMS recibido en el número corto.
// Formato del SMS (lo genera la app automáticamente):
//   EGTR <categoria> <latitud> <longitud> [clave=valor ...]
//   ej.: EGTR apagon 3.75012 8.78321 zona=toda
// Se aceptan varias líneas EGTR en un mismo SMS.
//
// Llamada: POST https://<proyecto>.supabase.co/functions/v1/sms-entrante?key=<SMS_SECRET>
//   Cuerpo JSON {"from":"+240222...","text":"EGTR ..."}  o formulario con From/Body (estilo Twilio).
//
// Variables (Supabase > Edge Functions > Secrets): SMS_SECRET
// Solo acepta SMS de números registrados en la app (perfil con ese teléfono).
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const CATS = ["policia","gas_si","gas_no","apagon","luz","robo","accidente","via","agua",
  "agua_si","incendio","bache","semaforo","cajero_si","cajero_no","red","basura","farmacia"];   // «otro» exige descripción: solo desde la app
const CITIES: [string, number, number][] = [
  ["Malabo",3.7504,8.7832],["Bata",1.8639,9.7658],["Ebebiyin",2.1511,11.3353],["Mongomo",1.6274,11.3164],
  ["Evinayong",1.4367,10.5672],["Ciudad de la Paz",1.594,10.82],["Luba",3.4568,8.5547],["Riaba",3.387,8.768],
  ["Baney",3.704,8.91],["Rebola",3.718,8.836],["Aconibe",1.297,10.937],["Añisok",1.865,10.766],["Niefang",1.843,10.233],
  ["Micomeseng",2.136,10.613],["Nsork",1.133,11.256],["Mbini",1.574,9.62],["Cogo",1.085,9.695],["San Antonio de Palé",-1.407,5.632],
];
const nearest = (la: number, lo: number) =>
  CITIES.reduce((m, c) => { const d = (la - c[1]) ** 2 + (lo - c[2]) ** 2; return d < m[1] ? [c[0], d] as [string, number] : m; }, ["", 1e9] as [string, number])[0];

// Número de teléfono -> identificador irreversible (no se guarda el número)
async function deviceFromPhone(phone: string): Promise<string> {
  const salt = Deno.env.get("SMS_SALT") ?? "egtr";
  const h = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(salt + phone.replace(/\D/g, ""))));
  h[6] = (h[6] & 0x0f) | 0x50; h[8] = (h[8] & 0x3f) | 0x80;
  const x = [...h.slice(0, 16)].map(b => b.toString(16).padStart(2, "0")).join("");
  return `${x.slice(0,8)}-${x.slice(8,12)}-${x.slice(12,16)}-${x.slice(16,20)}-${x.slice(20,32)}`;
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const secret = Deno.env.get("SMS_SECRET");
  if (!secret || (url.searchParams.get("key") !== secret && req.headers.get("x-egtr-secret") !== secret)) {
    return new Response("No autorizado", { status: 401 });
  }
  let from = "", text = "";
  const ct = req.headers.get("content-type") ?? "";
  if (ct.includes("application/json")) { const j = await req.json(); from = j.from ?? j.From ?? ""; text = j.text ?? j.Body ?? j.body ?? ""; }
  else { const f = await req.formData(); from = String(f.get("From") ?? f.get("from") ?? ""); text = String(f.get("Body") ?? f.get("text") ?? ""); }
  if (!from || !text) return new Response("Faltan datos", { status: 400 });

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  // v2.4: solo se aceptan SMS de teléfonos registrados en la app (el reporte queda a nombre de esa cuenta)
  const { data: uid } = await sb.rpc("usuario_por_telefono", { p_tel: from });
  if (!uid) {
    const msg = "EG Tiempo Real: este número no está registrado. Regístrese en la app con este teléfono para reportar por SMS.";
    return new Response(JSON.stringify({ ok: 0, errores: ["no registrado"], respuesta: msg }), { headers: { "content-type": "application/json" } });
  }
  const device = uid as string;
  let ok = 0; const errores: string[] = [];

  for (const raw of text.split(/\r?\n/)) {
    // v3.1: «EGTR apagon 3.75 8.78 [clave=valor…] @Ela Nguema» → todo lo que va tras « @» es la localidad, barrio o zona
    const at = raw.indexOf(" @"), line = at >= 0 ? raw.slice(0, at) : raw, zona = at >= 0 ? raw.slice(at + 2).trim().slice(0, 60) : "";
    const p = line.trim().split(/\s+/);
    if (p[0]?.toUpperCase() !== "EGTR") continue;
    const cat = (p[1] ?? "").toLowerCase(), lat = parseFloat(p[2]), lng = parseFloat(p[3]);
    if (!CATS.includes(cat) || !isFinite(lat) || !isFinite(lng)) { errores.push(line); continue; }
    const extra: Record<string, string> = {};
    for (const kv of p.slice(4)) { const [k, v] = kv.split("="); if (k && v && /^[a-z]{2,12}$/.test(k)) extra[k] = v.slice(0, 20); }
    const { error } = await sb.rpc("enviar_reporte", {
      p_category: cat, p_lat: lat, p_lng: lng, p_lat_inf: lat, p_lng_inf: lng, p_accuracy: null,
      p_city: nearest(lat, lng), p_note: null, p_device: device, p_extra: extra, p_canal: "sms", p_zona: zona || null,
    });
    if (error) errores.push(`${cat}: ${error.message}`); else ok++;
  }
  // Texto de respuesta: la pasarela puede reenviarlo como SMS al ciudadano
  const msg = ok ? `EG Tiempo Real: ${ok} reporte(s) recibido(s). Gracias.` : "EG Tiempo Real: formato no reconocido.";
  return new Response(JSON.stringify({ ok, errores, respuesta: msg }), { headers: { "content-type": "application/json" } });
});
