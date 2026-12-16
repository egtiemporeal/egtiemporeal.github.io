// EG Tiempo Real · Resumen diario de la ciudad por SMS o WhatsApp (Supabase Edge Function «resumen-diario»)
//
// Se ejecuta cada hora (pg_cron + pg_net, README apartado I) y envía el resumen a quien lo pidió para esa hora.
// Secrets: WEBHOOK_SECRET (el mismo que «notificar»), TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN,
//          TWILIO_MESSAGING_SERVICE_SID (SMS) y, para WhatsApp, TWILIO_WHATSAPP_FROM (p. ej. whatsapp:+14155238886)
//          APP_URL (p. ej. https://egtiemporeal.github.io/)
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const N: Record<string, Record<string, string>> = {
  es: { policia: "controles", gas_si: "gasolineras con combustible", gas_no: "sin combustible", apagon: "apagones", luz: "vuelta de la luz",
        robo: "robos", accidente: "accidentes", via: "vías cortadas", agua: "cortes de agua", agua_si: "vuelta del agua", incendio: "incendios",
        bache: "baches", semaforo: "semáforos averiados", cajero_si: "cajeros con dinero", cajero_no: "cajeros sin dinero", red: "sin red móvil",
        basura: "basura", farmacia: "farmacias abiertas", otro: "otros",
        t: "EG Tiempo Real · {c} hoy", nada: "Sin incidencias activas.", av: "Avisos oficiales", corte: "Corte programado", guardia: "Farmacia de guardia", baja: "Para darse de baja: menú de la app." },
  fr: { policia: "contrôles", gas_si: "stations avec carburant", gas_no: "sans carburant", apagon: "coupures", luz: "courant revenu",
        robo: "vols", accidente: "accidents", via: "routes coupées", agua: "coupures d’eau", agua_si: "eau revenue", incendio: "incendies",
        bache: "nids-de-poule", semaforo: "feux en panne", cajero_si: "DAB avec argent", cajero_no: "DAB vides", red: "sans réseau",
        basura: "ordures", farmacia: "pharmacies ouvertes", otro: "autres",
        t: "EG Tiempo Real · {c} aujourd’hui", nada: "Aucun incident actif.", av: "Avis officiels", corte: "Coupure programmée", guardia: "Pharmacie de garde", baja: "Désinscription : menu de l’app." },
  en: { policia: "checkpoints", gas_si: "stations with fuel", gas_no: "without fuel", apagon: "power cuts", luz: "power back",
        robo: "robberies", accidente: "accidents", via: "closed roads", agua: "water cuts", agua_si: "water back", incendio: "fires",
        bache: "potholes", semaforo: "broken traffic lights", cajero_si: "ATMs with cash", cajero_no: "empty ATMs", red: "no network",
        basura: "rubbish", farmacia: "open pharmacies", otro: "other",
        t: "EG Tiempo Real · {c} today", nada: "No active incidents.", av: "Official notices", corte: "Scheduled cut", guardia: "Duty pharmacy", baja: "To unsubscribe: app menu." },
};
const hora = (s: string) => new Date(s).toLocaleString("es-ES", { timeZone: "Africa/Malabo", weekday: "short", hour: "2-digit", minute: "2-digit" });

function texto(s: any): string {
  const L = N[s.idioma] ?? N.es;
  const res = (s.resumen as any[]).map(x => `${L[x.c] ?? x.c}: ${x.n}`).join(" · ");
  const av = (s.avisos as any[]).slice(0, 4).map(a => `• ${a.tipo === "corte" ? L.corte + ": " : a.tipo === "guardia" ? L.guardia + ": " : ""}${a.t} (${hora(a.i)}–${hora(a.f)})`).join("\n");
  return [L.t.replace("{c}", s.ciudad), res || L.nada, av ? `${L.av}:\n${av}` : "", Deno.env.get("APP_URL") ?? "", L.baja].filter(Boolean).join("\n").slice(0, 640);
}
const e164 = (t: string) => { const d = t.replace(/[^0-9+]/g, ""); return d.startsWith("+") ? d : d.length === 9 ? "+240" + d : "+" + d; };

Deno.serve(async (req) => {
  if (req.headers.get("x-egtr-secret") !== Deno.env.get("WEBHOOK_SECRET")) return new Response("No autorizado", { status: 401 });
  const sid = Deno.env.get("TWILIO_ACCOUNT_SID"), tok = Deno.env.get("TWILIO_AUTH_TOKEN");
  if (!sid || !tok) return new Response("Falta configurar Twilio", { status: 500 });
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data, error } = await sb.rpc("resumenes_pendientes");
  if (error) return new Response(error.message, { status: 500 });
  let ok = 0; const fallos: string[] = [];
  for (const s of data ?? []) {
    const to = e164(s.telefono), wa = s.canal === "whatsapp" && Deno.env.get("TWILIO_WHATSAPP_FROM");
    const body = new URLSearchParams({ To: wa ? `whatsapp:${to}` : to, Body: texto(s) });
    if (wa) body.set("From", Deno.env.get("TWILIO_WHATSAPP_FROM")!); else body.set("MessagingServiceSid", Deno.env.get("TWILIO_MESSAGING_SERVICE_SID") ?? "");
    const r = await fetch(`https://api.twilio.com/2010-04-01/Accounts/${sid}/Messages.json`, {
      method: "POST", headers: { authorization: "Basic " + btoa(`${sid}:${tok}`), "content-type": "application/x-www-form-urlencoded" }, body });
    if (r.ok) { ok++; await sb.rpc("resumen_enviado", { p_id: s.id }); } else fallos.push(`${to}: ${r.status}`);
  }
  return new Response(JSON.stringify({ enviados: ok, fallos }), { headers: { "content-type": "application/json" } });
});
