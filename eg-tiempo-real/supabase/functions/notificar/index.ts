// EG Tiempo Real · Avisos push «cerca de mis lugares» (Supabase Edge Function)
//
// Se dispara con un Database Webhook (Supabase > Database > Webhooks):
//   Tabla: public.reports · Eventos: INSERT y UPDATE · Tipo: Supabase Edge Function «notificar»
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
  const { type, record: r, old_record: o } = await req.json();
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
