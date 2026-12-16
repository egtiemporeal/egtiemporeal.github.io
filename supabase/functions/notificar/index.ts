// EG Tiempo Real · Avisos push «cerca de mis lugares» (Supabase Edge Function)
//
// Se dispara con dos Database Webhooks (Supabase > Database > Webhooks), tipo Supabase Edge Function «notificar»:
//   1) Tabla public.reports · Eventos INSERT y UPDATE      2) Tabla public.avisos · Evento INSERT (avisos oficiales, v2.5)
//   Cabecera HTTP añadida: x-egtr-secret: <WEBHOOK_SECRET>
//
// Variables (Secrets): VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_CONTACT (mailto:...), WEBHOOK_SECRET
// v3 (app nativa): FCM_SERVICE_ACCOUNT = contenido completo del JSON de la cuenta de servicio de Firebase
//   (Firebase > Configuración del proyecto > Cuentas de servicio > Generar nueva clave privada).
//   Las suscripciones de la app nativa se guardan con endpoint «fcm:<token>».
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import webpush from "npm:web-push@3.6.7";

const NAMES: Record<string, [string, string]> = {
  policia: ["Control en vía", "Contrôle routier"], gas_si: ["Gasolinera con combustible", "Station avec carburant"],
  gas_no: ["Gasolinera sin combustible", "Station sans carburant"], apagon: ["Apagón", "Coupure d’électricité"],
  luz: ["Volvió la luz", "Électricité revenue"], robo: ["Robo / asalto", "Vol / agression"], accidente: ["Accidente", "Accident"],
  via: ["Vía cortada / inundación", "Route coupée / inondation"], agua: ["Corte de agua", "Coupure d’eau"],
  agua_si: ["Volvió el agua", "Eau revenue"], incendio: ["Incendio", "Incendie"], bache: ["Bache / obra peligrosa", "Nid-de-poule / travaux"],
  semaforo: ["Semáforo averiado", "Feu en panne"], cajero_si: ["Cajero con dinero", "DAB avec argent"], cajero_no: ["Cajero sin dinero", "DAB sans argent"],
  red: ["Sin red móvil / internet", "Pas de réseau / internet"], basura: ["Basura acumulada", "Ordures accumulées"],
  farmacia: ["Farmacia de guardia abierta", "Pharmacie de garde ouverte"], otro: ["Otro incidente", "Autre incident"],
};
const dist = (a: number, b: number, c: number, d: number) => {
  const r = Math.PI / 180, x = (c - a) * r, y = (d - b) * r;
  const h = Math.sin(x / 2) ** 2 + Math.cos(a * r) * Math.cos(c * r) * Math.sin(y / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
};
const fmt = (m: number) => m < 1000 ? `${Math.round(m / 10) * 10} m` : `${(m / 1000).toFixed(1)} km`;

if (Deno.env.get("VAPID_PUBLIC_KEY") && Deno.env.get("VAPID_PRIVATE_KEY"))
  webpush.setVapidDetails(Deno.env.get("VAPID_CONTACT") ?? "mailto:admin@example.org",
    Deno.env.get("VAPID_PUBLIC_KEY")!, Deno.env.get("VAPID_PRIVATE_KEY")!);

// ---------- Firebase Cloud Messaging (API HTTP v1) para la app nativa ----------
let fcmTok: { t: string; exp: number } | null = null;
const SA = (() => { try { return JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") ?? ""); } catch { return null; } })();
const b64u = (b: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof b === "string" ? new TextEncoder().encode(b) : new Uint8Array(b as ArrayBuffer);
  let s = ""; for (const x of bytes) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
async function fcmAccess(): Promise<string> {
  if (fcmTok && fcmTok.exp > Date.now() + 60_000) return fcmTok.t;
  const now = Math.floor(Date.now() / 1000);
  const head = b64u(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const body = b64u(JSON.stringify({ iss: SA.client_email, scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600 }));
  const pem = String(SA.private_key).replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${head}.${body}`));
  const r = await fetch("https://oauth2.googleapis.com/token", { method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${head}.${body}.${b64u(sig)}` }) });
  const j = await r.json(); if (!j.access_token) throw new Error("FCM: no se obtuvo token de acceso");
  fcmTok = { t: j.access_token, exp: Date.now() + (j.expires_in ?? 3600) * 1000 };
  return fcmTok.t;
}
// Envía a una suscripción (web push o FCM). Devuelve false si la suscripción ya no existe y debe borrarse.
async function enviar(s: any, msg: { title: string; body: string; tag: string; url: string }, ttl: number): Promise<boolean | null> {
  if (String(s.endpoint).startsWith("fcm:")) {
    if (!SA) return null;
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${SA.project_id}/messages:send`, {
      method: "POST", headers: { authorization: `Bearer ${await fcmAccess()}`, "content-type": "application/json" },
      body: JSON.stringify({ message: { token: String(s.endpoint).slice(4),
        notification: { title: msg.title, body: msg.body }, data: { url: msg.url, tag: msg.tag },
        android: { priority: "high", ttl: `${ttl}s`, collapse_key: msg.tag.slice(0, 60),
          notification: { channel_id: "avisos", tag: msg.tag, default_sound: true, default_vibrate_timings: true } },
        apns: { headers: { "apns-priority": "10", "apns-collapse-id": msg.tag.slice(0, 60) }, payload: { aps: { sound: "default" } } } } }) });
    if (r.ok) return true;
    const t = await r.text();
    return r.status === 404 || /UNREGISTERED|INVALID_ARGUMENT.*registration/i.test(t) ? false : null;
  }
  if (!Deno.env.get("VAPID_PRIVATE_KEY") || s.p256dh === "-") return null;
  try {
    await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify(msg), { TTL: ttl });
    return true;
  } catch (e: any) { return e?.statusCode === 404 || e?.statusCode === 410 ? false : null; }
}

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
    const ok = await enviar(s, { title: "EG Tiempo Real", body: confirmado ? `${body} · ${fr ? "confirmé" : "confirmado"}` : body, tag: r.id, url: `./?rep=${r.id}` }, 3600);
    if (ok) enviados++; else if (ok === false) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
  }
  return new Response(JSON.stringify({ enviados }), { headers: { "content-type": "application/json" } });
});

// ---------- v2.5: avisos oficiales a quien tenga un lugar guardado en la zona (o en la ciudad) ----------
const CITIES: [string, number, number][] = [["Malabo",3.7504,8.7832],["Bata",1.8639,9.7658],["Ebebiyin",2.1511,11.3353],["Mongomo",1.6274,11.3164],
  ["Evinayong",1.4367,10.5672],["Ciudad de la Paz",1.594,10.82],["Luba",3.4568,8.5547],["Riaba",3.387,8.768],["Baney",3.704,8.91],["Rebola",3.718,8.836],
  ["Aconibe",1.297,10.937],["Añisok",1.865,10.766],["Niefang",1.843,10.233],["Micomeseng",2.136,10.613],["Nsork",1.133,11.256],["Mbini",1.574,9.62],["Cogo",1.085,9.695],["San Antonio de Palé",-1.407,5.632]];
async function avisoOficial(a: any) {
  if (!a) return new Response("ignorado");
  if (a.tipo === "guardia") return new Response("farmacia de guardia: sin aviso push");   // v4.0: se consultan en la app
  const fh = (x: string) => new Date(x).toLocaleString("es-ES", { timeZone: "Africa/Malabo", weekday: "short", day: "numeric", hour: "2-digit", minute: "2-digit" });
  if (a.tipo === "corte") a = { ...a, titulo: `${a.titulo} · ${fh(a.inicio)} – ${fh(a.fin)}` };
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
    const ok = await enviar(s, { title: `✓ ${org.nombre}`, body: a.titulo, tag: "aviso-" + a.id, url: `./?aviso=${a.id}` }, 6 * 3600);
    if (ok) enviados++; else if (ok === false) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
  }
  return new Response(JSON.stringify({ enviados }), { headers: { "content-type": "application/json" } });
}
