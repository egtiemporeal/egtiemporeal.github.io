-- =====================================================================
-- EG Tiempo Real · Base de datos v2 (Supabase / PostgreSQL)
-- Ejecutar COMPLETO en Supabase > SQL Editor > New query > Run.
-- Es re-ejecutable y migra automáticamente una instalación v1.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------- Utilidad: distancia en metros (haversine) ----------
create or replace function public.dist_m(a_lat double precision, a_lng double precision,
                                         b_lat double precision, b_lng double precision)
returns double precision language sql immutable as $$
  select 2 * 6371000 * asin(sqrt(
    power(sin(radians(b_lat - a_lat) / 2), 2) +
    cos(radians(a_lat)) * cos(radians(b_lat)) * power(sin(radians(b_lng - a_lng) / 2), 2)))
$$;

-- ---------- 1. Lugares de referencia (gasolineras y barrios) ----------
create table if not exists public.lugares (
  id      uuid primary key default gen_random_uuid(),
  tipo    text not null check (tipo in ('gasolinera','barrio')),
  nombre  text not null check (char_length(nombre) between 2 and 80),
  ciudad  text,
  lat     double precision not null,
  lng     double precision not null,
  activo  boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists lugares_geo_idx on public.lugares (tipo, lat, lng);

-- ---------- 2. Reportes (públicos, sin datos del informante) ----------
create table if not exists public.reports (
  id          uuid primary key default gen_random_uuid(),
  category    text not null,
  lat         double precision not null,
  lng         double precision not null,
  accuracy_m  integer,
  city        text,
  note        text,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  confirms    integer not null default 0,
  denies      integer not null default 0
);
alter table public.reports add column if not exists extra        jsonb not null default '{}'::jsonb;
alter table public.reports add column if not exists n_reportes   integer not null default 1;
alter table public.reports add column if not exists last_at      timestamptz not null default now();
alter table public.reports add column if not exists lugar_id     uuid references public.lugares(id) on delete set null;
alter table public.reports add column if not exists lugar_nombre text;
alter table public.reports add column if not exists barrio       text;
alter table public.reports add column if not exists oculto       boolean not null default false;

alter table public.reports drop constraint if exists reports_category_check;
alter table public.reports add constraint reports_category_check
  check (category in ('policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua'));
alter table public.reports drop constraint if exists reports_lat_check;
alter table public.reports add constraint reports_lat_check check (lat between -1.70 and 4.00);
alter table public.reports drop constraint if exists reports_lng_check;
alter table public.reports add constraint reports_lng_check check (lng between 5.40 and 11.40);
alter table public.reports drop constraint if exists reports_note_check;
alter table public.reports add constraint reports_note_check check (char_length(note) <= 140);

create index if not exists reports_expires_idx on public.reports (expires_at);
create index if not exists reports_geo_idx     on public.reports (category, lat, lng);

-- ---------- 3. Dispositivos: reputación y bloqueo (privado) ----------
create table if not exists public.devices (
  device_id  uuid primary key,
  score      integer not null default 0,
  bloqueado  boolean not null default false,
  created_at timestamptz not null default now()
);

-- ---------- 4. Autoría (privado): quién reportó y DESDE DÓNDE ----------
create table if not exists public.report_authors (
  report_id  uuid references public.reports(id) on delete cascade,
  device_id  uuid not null,
  created_at timestamptz not null default now()
);
alter table public.report_authors add column if not exists lat_inf  double precision;
alter table public.report_authors add column if not exists lng_inf  double precision;
alter table public.report_authors add column if not exists accuracy integer;
alter table public.report_authors add column if not exists canal    text not null default 'app';
-- v1 tenía clave primaria solo en report_id: se cambia para admitir varios informantes
alter table public.report_authors drop constraint if exists report_authors_pkey;
alter table public.report_authors add constraint report_authors_pkey primary key (report_id, device_id);
create index if not exists report_authors_dev_idx on public.report_authors (device_id, created_at);

-- ---------- 5. Votos ----------
create table if not exists public.votes (
  report_id  uuid references public.reports(id) on delete cascade,
  device_id  uuid not null,
  vote       smallint not null check (vote in (-1,1)),
  created_at timestamptz not null default now(),
  primary key (report_id, device_id)
);

-- ---------- 6. Administradores (moderación) ----------
create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid())
$$;

-- ---------- 7. Suscripciones a avisos en segundo plano (push) ----------
create table if not exists public.push_subs (
  endpoint   text primary key,
  p256dh     text not null,
  auth       text not null,
  lugares    jsonb not null default '[]'::jsonb,   -- [{nombre,lat,lng,radio}]
  categorias jsonb not null default '[]'::jsonb,   -- ["apagon","gas_si",...]
  idioma     text not null default 'es',
  updated_at timestamptz not null default now()
);

-- ---------- 8. Seguridad (RLS) ----------
alter table public.reports        enable row level security;
alter table public.report_authors enable row level security;
alter table public.votes          enable row level security;
alter table public.devices        enable row level security;
alter table public.lugares        enable row level security;
alter table public.admins         enable row level security;
alter table public.push_subs      enable row level security;

drop policy if exists "leer reportes" on public.reports;
create policy "leer reportes" on public.reports for select to anon, authenticated
  using (not oculto and (category <> 'robo' or created_at < now() - interval '10 minutes'));
drop policy if exists "admin reportes" on public.reports;
create policy "admin reportes" on public.reports for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "leer lugares" on public.lugares;
create policy "leer lugares" on public.lugares for select to anon, authenticated using (activo);
drop policy if exists "admin lugares" on public.lugares;
create policy "admin lugares" on public.lugares for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admin dispositivos" on public.devices;
create policy "admin dispositivos" on public.devices for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admin ve admins" on public.admins;
create policy "admin ve admins" on public.admins for select to authenticated using (user_id = auth.uid());
-- report_authors, votes, push_subs: sin políticas => inaccesibles salvo funciones

-- ---------- 9. Vista de reportes activos ----------
drop view if exists public.reports_activos;
create view public.reports_activos with (security_invoker = true) as
  select id, category, lat, lng, accuracy_m, city, barrio, lugar_id, lugar_nombre, note, extra,
         n_reportes, confirms, denies, created_at, last_at, expires_at
    from public.reports
   where expires_at > now()
     and denies < confirms + n_reportes + 2;

-- ---------- 10. Estadísticas agregadas (datos abiertos, sin coordenadas) ----------
drop view if exists public.estadisticas;
create view public.estadisticas as
  select (created_at at time zone 'Africa/Malabo')::date as dia,
         coalesce(city, 'Sin ciudad')  as ciudad,
         coalesce(barrio, 'Sin barrio') as barrio,
         category,
         count(*)::int                 as incidencias,
         sum(n_reportes)::int          as reportes
    from public.reports
   where not oculto and created_at > now() - interval '180 days'
   group by 1, 2, 3, 4;

-- ---------- 11. Enviar reporte ----------
drop function if exists public.enviar_reporte(text,double precision,double precision,integer,text,text,uuid,timestamptz);

create or replace function public.enviar_reporte(
  p_category text,
  p_lat double precision, p_lng double precision,           -- dónde ocurre
  p_lat_inf double precision, p_lng_inf double precision,   -- dónde está quien reporta
  p_accuracy integer, p_city text, p_note text, p_device uuid,
  p_created timestamptz default now(), p_extra jsonb default '{}'::jsonb, p_canal text default 'app'
) returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid; v_hours int; v_n int; v_created timestamptz; v_radio int;
  v_lat double precision := p_lat; v_lng double precision := p_lng;
  v_lugar lugares%rowtype; v_barrio text; v_score int; v_bloq boolean; v_oculto boolean := false;
begin
  if p_category not in ('policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua') then
    raise exception 'Categoría no válida';
  end if;

  insert into devices (device_id) values (p_device) on conflict do nothing;
  select score, bloqueado into v_score, v_bloq from devices where device_id = p_device;
  if v_bloq then raise exception 'BLOQUEADO'; end if;
  if v_score <= -5 then v_oculto := true; end if;          -- baja reputación: queda en revisión

  select count(*) into v_n from report_authors
   where device_id = p_device and created_at > now() - interval '1 hour';
  if v_n >= 10 then raise exception 'LIMITE: demasiados reportes'; end if;

  if p_accuracy is not null and p_accuracy > 500 then raise exception 'GPS impreciso'; end if;
  if p_lat_inf is null or p_lng_inf is null then raise exception 'Falta la ubicación del informante'; end if;
  if dist_m(p_lat_inf, p_lng_inf, p_lat, p_lng) > 2000 then
    raise exception 'El punto del suceso está a más de 2 km de usted';
  end if;

  v_created := greatest(least(coalesce(p_created, now()), now()), now() - interval '6 hours');
  v_hours := case p_category when 'policia' then 2 when 'gas_si' then 6 when 'gas_no' then 6
    when 'apagon' then 12 when 'luz' then 3 when 'robo' then 24 when 'accidente' then 3
    when 'via' then 12 when 'agua' then 12 end;
  v_radio := case p_category when 'policia' then 250 when 'accidente' then 200
    when 'gas_si' then 150 when 'gas_no' then 150 when 'robo' then 300 else 400 end;

  -- Ajustar a la gasolinera conocida más cercana (250 m)
  if p_category in ('gas_si','gas_no') then
    select * into v_lugar from lugares
     where tipo = 'gasolinera' and activo
       and lat between v_lat - 0.003 and v_lat + 0.003 and lng between v_lng - 0.003 and v_lng + 0.003
     order by dist_m(v_lat, v_lng, lat, lng) limit 1;
    if found and dist_m(v_lat, v_lng, v_lugar.lat, v_lugar.lng) <= 250 then
      v_lat := v_lugar.lat; v_lng := v_lugar.lng;
    else v_lugar := null; end if;
  end if;

  -- Barrio conocido más cercano (1,5 km)
  select nombre into v_barrio from lugares
   where tipo = 'barrio' and activo
     and lat between v_lat - 0.015 and v_lat + 0.015 and lng between v_lng - 0.015 and v_lng + 0.015
   order by dist_m(v_lat, v_lng, lat, lng) limit 1;

  -- Robos: no señalar la casa de la víctima (desplazamiento de ~100 m)
  if p_category = 'robo' then
    v_lat := v_lat + (random() - 0.5) * 0.0018;
    v_lng := v_lng + (random() - 0.5) * 0.0018;
  end if;

  -- ¿Ya existe un reporte activo igual muy cerca? Se suma en lugar de duplicar
  select id into v_id from reports
   where category = p_category and not oculto and expires_at > now()
     and lat between v_lat - 0.005 and v_lat + 0.005 and lng between v_lng - 0.005 and v_lng + 0.005
     and (v_lugar.id is null or lugar_id = v_lugar.id)
     and dist_m(v_lat, v_lng, lat, lng) <= v_radio
   order by dist_m(v_lat, v_lng, lat, lng) limit 1;

  if v_id is not null then
    if exists (select 1 from report_authors where report_id = v_id and device_id = p_device) then
      return v_id;                                         -- el mismo dispositivo no cuenta dos veces
    end if;
    update reports set n_reportes = n_reportes + 1, last_at = now(),
           expires_at = greatest(expires_at, v_created + make_interval(hours => v_hours)),
           extra = extra || coalesce(p_extra, '{}'::jsonb),
           note = coalesce(note, left(p_note, 140))
     where id = v_id;
  else
    insert into reports (category, lat, lng, accuracy_m, city, barrio, lugar_id, lugar_nombre, note, extra,
                         created_at, last_at, expires_at, oculto)
    values (p_category, v_lat, v_lng, p_accuracy, left(p_city, 60), v_barrio, v_lugar.id, v_lugar.nombre,
            left(p_note, 140), coalesce(p_extra, '{}'::jsonb), v_created, now(),
            v_created + make_interval(hours => v_hours), v_oculto)
    returning id into v_id;
  end if;

  insert into report_authors (report_id, device_id, lat_inf, lng_inf, accuracy, canal)
  values (v_id, p_device, p_lat_inf, p_lng_inf, p_accuracy, coalesce(p_canal, 'app'));

  -- Cierres automáticos
  if p_category = 'luz' then
    update reports set expires_at = now() where category = 'apagon' and expires_at > now()
       and lat between v_lat - 0.006 and v_lat + 0.006 and lng between v_lng - 0.006 and v_lng + 0.006
       and dist_m(v_lat, v_lng, lat, lng) <= 600;
  elsif p_category in ('gas_si','gas_no') then
    update reports set expires_at = now()
     where category = case p_category when 'gas_si' then 'gas_no' else 'gas_si' end
       and expires_at > now()
       and ((v_lugar.id is not null and lugar_id = v_lugar.id)
            or dist_m(v_lat, v_lng, lat, lng) <= 100);
  end if;

  return v_id;
end $$;

-- ---------- 12. Votar ----------
drop function if exists public.votar_reporte(uuid, uuid, smallint);
create or replace function public.votar_reporte(p_report uuid, p_device uuid, p_vote integer)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_vote not in (-1, 1) then raise exception 'Voto no válido'; end if;
  if exists (select 1 from report_authors where report_id = p_report and device_id = p_device) then
    return;                                                -- nadie vota su propio reporte
  end if;
  insert into votes (report_id, device_id, vote) values (p_report, p_device, p_vote) on conflict do nothing;
  if not found then return; end if;

  if p_vote = 1 then
    update reports set confirms = confirms + 1, last_at = now(),
           expires_at = least(expires_at + interval '1 hour', now() + interval '24 hours')
     where id = p_report;
  else
    update reports set denies = denies + 1 where id = p_report;
  end if;
  -- reputación de quienes lo reportaron
  update devices set score = greatest(-50, least(50, score + p_vote))
   where device_id in (select device_id from report_authors where report_id = p_report);
end $$;

-- ---------- 13. Guardar suscripción a avisos ----------
create or replace function public.guardar_suscripcion(p_endpoint text, p_p256dh text, p_auth text,
  p_lugares jsonb, p_categorias jsonb, p_idioma text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if jsonb_array_length(coalesce(p_lugares,'[]')) > 5 then raise exception 'Máximo 5 lugares'; end if;
  insert into push_subs (endpoint, p256dh, auth, lugares, categorias, idioma, updated_at)
  values (p_endpoint, p_p256dh, p_auth, coalesce(p_lugares,'[]'), coalesce(p_categorias,'[]'), coalesce(p_idioma,'es'), now())
  on conflict (endpoint) do update set p256dh = excluded.p256dh, auth = excluded.auth,
    lugares = excluded.lugares, categorias = excluded.categorias, idioma = excluded.idioma, updated_at = now();
end $$;

create or replace function public.borrar_suscripcion(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from push_subs where endpoint = p_endpoint
$$;

-- ---------- 14. Moderación ----------
create or replace function public.admin_bloquear(p_report uuid, p_bloquear boolean default true)
returns integer language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  update devices set bloqueado = p_bloquear
   where device_id in (select device_id from report_authors where report_id = p_report);
  get diagnostics n = row_count;
  if p_bloquear then update reports set oculto = true where id = p_report; end if;
  return n;
end $$;

create or replace function public.admin_reportes(p_horas integer default 48)
returns table (id uuid, category text, city text, barrio text, lugar_nombre text, note text,
               n_reportes int, confirms int, denies int, oculto boolean, created_at timestamptz,
               expires_at timestamptz, lat double precision, lng double precision,
               score_min int, bloqueados int, canales text)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select r.id, r.category, r.city, r.barrio, r.lugar_nombre, r.note, r.n_reportes, r.confirms, r.denies,
         r.oculto, r.created_at, r.expires_at, r.lat, r.lng,
         min(d.score)::int, count(*) filter (where d.bloqueado)::int, string_agg(distinct a.canal, ',')
    from reports r
    left join report_authors a on a.report_id = r.id
    left join devices d on d.device_id = a.device_id
   where r.created_at > now() - make_interval(hours => p_horas)
   group by r.id
   order by r.created_at desc
   limit 500;
end $$;

-- ---------- 15. Permisos ----------
revoke all on function public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text) from public;
revoke all on function public.votar_reporte(uuid,uuid,integer) from public;
revoke all on function public.guardar_suscripcion(text,text,text,jsonb,jsonb,text) from public;
revoke all on function public.borrar_suscripcion(text) from public;
revoke all on function public.admin_bloquear(uuid,boolean) from public;
revoke all on function public.admin_reportes(integer) from public;

grant execute on function public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text) to anon, authenticated;
grant execute on function public.votar_reporte(uuid,uuid,integer) to anon, authenticated;
grant execute on function public.guardar_suscripcion(text,text,text,jsonb,jsonb,text) to anon, authenticated;
grant execute on function public.borrar_suscripcion(text) to anon, authenticated;
grant execute on function public.admin_bloquear(uuid,boolean) to authenticated;
grant execute on function public.admin_reportes(integer) to authenticated;

grant select on public.reports, public.reports_activos, public.lugares, public.estadisticas to anon, authenticated;
grant insert, update, delete on public.lugares to authenticated;
grant update on public.reports to authenticated;
grant select, update on public.devices to authenticated;
grant select on public.admins to authenticated;

-- ---------- 16. Tiempo real ----------
do $$ begin
  alter publication supabase_realtime add table public.reports;
exception when duplicate_object then null; end $$;

-- ---------- 17. Mantenimiento: borra la ubicación del informante a los 30 días y los reportes al año ----------
create or replace function public.limpieza() returns void language sql security definer set search_path = public as $$
  update report_authors set lat_inf = null, lng_inf = null where created_at < now() - interval '30 days' and lat_inf is not null;
  delete from reports where expires_at < now() - interval '365 days';
  delete from push_subs where updated_at < now() - interval '180 days';
$$;
revoke all on function public.limpieza() from public;
-- Programarla cada noche (Supabase > Database > Extensions: activar pg_cron, y luego ejecutar):
-- select cron.schedule('egtr-limpieza', '30 2 * * *', 'select public.limpieza()');

-- ---------- 18. Dar permisos de moderador (después de crear el usuario en Authentication) ----------
-- insert into public.admins (user_id) select id from auth.users where email = 'su_correo@dominio' on conflict do nothing;
