// EG Tiempo Real · Avisos push «cerca de mis lugares» (Supabase Edge Function)
//
// Se dispara con dos Database Webhooks (Supabase > Database > Webhooks), tipo Supabase Edge Function «notificar»:
//   1) Tabla public.reports · Eventos INSERT y UPDATE      2) Tabla public.avisos · Evento INSERT (avisos oficiales, v2.5)
//   Cabecera HTTP añadida: x-egtr-secret: <WEBHOOK_SECRET>
//
// Variables (Secrets): VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_CONTACT (mailto:...), WEBHOOK_SECRET
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import webpush from "npm:web-push@3.6.7";

const NAMES: Record<string, [string, string]> = {
  policia: ["Control en vía", "Contrôle routier"], gas_si: ["Gasolinera con combustible", "Station avec carburant"],
  gas_no: ["Gasolinera sin combustible", "Station sans carburant"], apagon: ["Apagón", "Coupure d’électricité"],
  luz: ["Volvió la luz", "Électricité revenue"], robo: ["Robo / asalto", "Vol / agression"], accidente: ["Accidente", "Accident"],
  via: ["Vía cortada / inundación", "Route coupée / inondation"], agua: ["Corte de agua", "Coupure d’eau"],
};
const dist = (a: number, b: number, c: number, d: number) => {
  const r = Math.PI / 180, x = (c - a) * r, y = (d - b) * r;
  const h = Math.sin(x / 2) ** 2 + Math.cos(a * r) * Math.cos(c * r) * Math.sin(y / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
};
const fmt = (m: number) => m < 1000 ? `${Math.round(m / 10) * 10} m` : `${(m / 1000).toFixed(1)} km`;

webpush.setVapidDetails(Deno.env.get("VAPID_CONTACT") ?? "mailto:admin@example.org",
  Deno.env.get("VAPID_PUBLIC_KEY")!, Deno.env.get("VAPID_PRIVATE_KEY")!);

Deno.serve(async (req) => {
  if (req.headers.get("x-egtr-secret") !== Deno.env.get("WEBHOOK_SECRET")) return new Response("No autorizado", { status: 401 });
  const { type, table, record: r, old_record: o } = await req.json();
  if (table === "avisos") return await avisoOficial(r);
  if (!r || r.oculto || new Date(r.expires_at) < new Date()) return new Response("ignorado");
  // Avisar al crearse, y otra vez cuando llega a 3 reportes (confirmado). Los robos esperan a estar publicados.
  const nuevo = type === "INSERT", confirmado = type === "UPDATE" && o && o.n_reportes < 3 && r.n_reportes >= 3;
  if (!(nuevo || confirmado) || (r.category === "robo" && nuevo)) return new Response("sin aviso");

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: subs } = await sb.from("push_subs").select("*").contains("categorias", [r.category]).limit(5000);
  let enviados = 0;
  for (const s of subs ?? []) {
    const near = (s.lugares as any[]).map(p => ({ p, d: dist(p.lat, p.lng, r.lat, r.lng) }))
      .filter(x => x.d <= (x.p.radio ?? 1000)).sort((a, b) => a.d - b.d)[0];
    if (!near) continue;
    const fr = s.idioma === "fr", n = NAMES[r.category]?.[fr ? 1 : 0] ?? r.category;
    const body = fr ? `${n} à ${fmt(near.d)} de « ${near.p.nombre} »` : `${n} a ${fmt(near.d)} de «${near.p.nombre}»`;
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
        JSON.stringify({ title: "EG Tiempo Real", body: confirmado ? `${body} · ${fr ? "confirmé" : "confirmado"}` : body, tag: r.id, url: "./" }),
        { TTL: 3600 });
      enviados++;
    } catch (e: any) {
      if (e?.statusCode === 404 || e?.statusCode === 410) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
    }
  }
  return new Response(JSON.stringify({ enviados }), { headers: { "content-type": "application/json" } });
});

// ---------- v2.5: avisos oficiales a quien tenga un lugar guardado en la zona (o en la ciudad) ----------
const CITIES: [string, number, number][] = [["Malabo",3.7504,8.7832],["Bata",1.8639,9.7658],["Ebebiyin",2.1511,11.3353],["Mongomo",1.6274,11.3164],
  ["Evinayong",1.4367,10.5672],["Ciudad de la Paz",1.594,10.82],["Luba",3.4568,8.5547],["Riaba",3.387,8.768],["Baney",3.704,8.91],["Rebola",3.718,8.836],
  ["Aconibe",1.297,10.937],["Añisok",1.865,10.766],["Niefang",1.843,10.233],["Micomeseng",2.136,10.613],["Nsork",1.133,11.256],["Mbini",1.574,9.62],["Cogo",1.085,9.695],["San Antonio de Palé",-1.407,5.632]];
async function avisoOficial(a: any) {
  if (!a) return new Response("ignorado");
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: org } = await sb.from("organismos").select("nombre,verificado").eq("id", a.organismo_id).single();
  if (!org?.verificado) return new Response("organismo no verificado");
  const c = CITIES.find(x => x[0] === a.ciudad);
  const { data: subs } = await sb.from("push_subs").select("*").limit(5000);
  let enviados = 0;
  for (const s of subs ?? []) {
    const hit = (s.lugares as any[]).some(p => a.lat != null ? dist(p.lat, p.lng, a.lat, a.lng) <= (a.radio_m ?? 1000) + (p.radio ?? 1000)
                                                     : c ? dist(p.lat, p.lng, c[1], c[2]) <= 15000 : false);
    if (!hit) continue;
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
        JSON.stringify({ title: `✓ ${org.nombre}`, body: a.titulo, tag: "aviso-" + a.id, url: `./?aviso=${a.id}` }), { TTL: 6 * 3600 });
      enviados++;
    } catch (e: any) {
      if (e?.statusCode === 404 || e?.statusCode === 410) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
    }
  }
  return new Response(JSON.stringify({ enviados }), { headers: { "content-type": "application/json" } });
}
