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
-- v4.0: también farmacias y puntos de referencia (mercados, iglesias, colegios…) propuestos por los usuarios
alter table public.lugares drop constraint if exists lugares_tipo_check;
alter table public.lugares add constraint lugares_tipo_check check (tipo in ('gasolinera','barrio','farmacia','referencia'));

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
  check (category in ('policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua',
                     'agua_si','incendio','bache','semaforo','cajero_si','cajero_no','red','basura','farmacia','otro'));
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

-- ---------- 6 bis. Perfiles de usuario (v2.4: registro obligatorio) ----------
-- Solo el propio usuario y los moderadores ven estos datos. Los reportes se publican sin nombre.
create table if not exists public.profiles (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  nombre     text not null default '' check (char_length(nombre) <= 60),
  apellidos  text not null default '' check (char_length(apellidos) <= 80),
  telefono   text not null default '' check (char_length(telefono) <= 20),
  ciudad     text not null default '' check (char_length(ciudad) <= 60),
  created_at timestamptz not null default now()
);
alter table public.profiles add column if not exists telefono_norm text
  generated always as (right(regexp_replace(telefono, '\D', '', 'g'), 9)) stored;
create index if not exists profiles_tel_idx on public.profiles (telefono_norm);

-- Crear el perfil automáticamente al registrarse, con los datos del formulario
create or replace function public.crear_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (user_id, nombre, apellidos, telefono, ciudad)
  values (new.id,
          left(coalesce(new.raw_user_meta_data->>'nombre',''), 60),
          left(coalesce(new.raw_user_meta_data->>'apellidos',''), 80),
          left(coalesce(nullif(new.raw_user_meta_data->>'telefono',''), new.phone, ''), 20),
          left(coalesce(new.raw_user_meta_data->>'ciudad',''), 60))
  on conflict (user_id) do nothing;
  return new;
end $$;
drop trigger if exists al_registrarse on auth.users;
create trigger al_registrarse after insert on auth.users for each row execute function public.crear_perfil();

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
alter table public.profiles       enable row level security;

drop policy if exists "leer reportes" on public.reports;
-- v2.3: todo lo reportado es visible al instante para todos (los robos conservan el desplazamiento de ~100 m)
create policy "leer reportes" on public.reports for select to anon, authenticated
  using (not oculto);   -- v2.5: cualquiera puede consultar; reportar y votar exige cuenta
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
drop policy if exists "mi perfil" on public.profiles;
create policy "mi perfil" on public.profiles for select to authenticated using (user_id = auth.uid() or public.is_admin());
drop policy if exists "editar mi perfil" on public.profiles;
create policy "editar mi perfil" on public.profiles for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
-- report_authors, votes, push_subs: sin políticas => inaccesibles salvo funciones

-- v3.1: localidad, barrio o zona que escribe quien reporta (además de las coordenadas)
alter table public.reports        add column if not exists zona text;
alter table public.report_authors add column if not exists zona text;
-- v4.5: calle más cercana y localidad (OpenStreetMap), calculadas en el teléfono al reportar
alter table public.reports add column if not exists calle     text;
alter table public.reports add column if not exists localidad text;

-- ---------- 9. Vista de reportes activos ----------
drop view if exists public.reports_activos;
create view public.reports_activos with (security_invoker = true) as
  select id, category, lat, lng, accuracy_m, city, barrio, zona, lugar_id, lugar_nombre, note, extra,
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

-- ---------- 10 bis. Informes: una fila por incidencia, sin coordenadas ni datos del informante ----------
drop view if exists public.informe_reportes;
create view public.informe_reportes as
  select id, category, city, barrio, zona, calle, localidad, lugar_nombre, extra, n_reportes, confirms, denies,
         created_at, last_at, expires_at,
         expires_at < created_at + make_interval(hours => case category when 'policia' then 2 when 'gas_si' then 6
           when 'gas_no' then 6 when 'apagon' then 12 when 'luz' then 3 when 'robo' then 24 when 'accidente' then 3
           when 'agua_si' then 3 when 'incendio' then 3 when 'bache' then 168 when 'semaforo' then 24 when 'cajero_si' then 4
           when 'cajero_no' then 6 when 'red' then 6 when 'basura' then 72 else 12 end) as cerrado_antes
    from public.reports
   where not oculto and created_at > now() - interval '400 days';

-- ---------- 11. Enviar reporte ----------
drop function if exists public.enviar_reporte(text,double precision,double precision,integer,text,text,uuid,timestamptz);

drop function if exists public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text);
drop function if exists public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text,text);
create or replace function public.enviar_reporte(
  p_category text,
  p_lat double precision, p_lng double precision,           -- dónde ocurre
  p_lat_inf double precision, p_lng_inf double precision,   -- dónde está quien reporta
  p_accuracy integer, p_city text, p_note text, p_device uuid,
  p_created timestamptz default now(), p_extra jsonb default '{}'::jsonb, p_canal text default 'app',
  p_zona text default null,                                 -- v3.1: localidad, barrio o zona escrita por el informante
  p_calle text default null, p_localidad text default null  -- v4.5: calle y localidad automáticas
) returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid; v_hours int; v_n int; v_created timestamptz; v_radio int;
  v_lat double precision := p_lat; v_lng double precision := p_lng;
  v_dev uuid := coalesce(auth.uid(), p_device);
  v_lugar lugares%rowtype; v_barrio text; v_score int; v_bloq boolean; v_oculto boolean := false;
  v_zona text := nullif(left(regexp_replace(trim(coalesce(p_zona, '')), '\s+', ' ', 'g'), 60), '');
begin
  if p_category not in ('policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua',
                     'agua_si','incendio','bache','semaforo','cajero_si','cajero_no','red','basura','farmacia','otro') then
    raise exception 'Categoría no válida';
  end if;

  if v_dev is null then raise exception 'NO_AUTH: inicie sesión'; end if;
  insert into devices (device_id) values (v_dev) on conflict do nothing;
  select score, bloqueado into v_score, v_bloq from devices where device_id = v_dev;
  if v_bloq then raise exception 'BLOQUEADO'; end if;
  if v_score <= -5 then v_oculto := true; end if;          -- baja reputación: queda en revisión

  select count(*) into v_n from report_authors
   where device_id = v_dev and created_at > now() - interval '1 hour';
  if v_n >= 10 then raise exception 'LIMITE: demasiados reportes'; end if;

  if p_accuracy is not null and p_accuracy > 500 then raise exception 'GPS impreciso'; end if;
  if p_lat_inf is null or p_lng_inf is null then raise exception 'Falta la ubicación del informante'; end if;
  if dist_m(p_lat_inf, p_lng_inf, p_lat, p_lng) > 2000 then
    raise exception 'El punto del suceso está a más de 2 km de usted';
  end if;

  v_created := greatest(least(coalesce(p_created, now()), now()), now() - interval '6 hours');
  v_hours := case p_category when 'policia' then 2 when 'gas_si' then 6 when 'gas_no' then 6
    when 'apagon' then 12 when 'luz' then 3 when 'robo' then 24 when 'accidente' then 3
    when 'via' then 12 when 'agua' then 12 when 'agua_si' then 3 when 'incendio' then 3 when 'bache' then 168
    when 'semaforo' then 24 when 'cajero_si' then 4 when 'cajero_no' then 6 when 'red' then 6
    when 'basura' then 72 when 'farmacia' then 12 else 12 end;
  if p_category = 'otro' and char_length(trim(coalesce(p_note, ''))) < 3 and coalesce(p_extra->>'voz', '') <> '1' then
    raise exception 'Describa el incidente';
  end if;
  v_radio := case p_category when 'policia' then 250 when 'accidente' then 200
    when 'gas_si' then 150 when 'gas_no' then 150 when 'robo' then 300
    when 'incendio' then 300 when 'bache' then 80 when 'semaforo' then 100 when 'cajero_si' then 80 when 'cajero_no' then 80
    when 'red' then 1000 when 'basura' then 150 when 'farmacia' then 80 when 'otro' then 200 else 400 end;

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
   where category = p_category and p_category <> 'otro' and not oculto and expires_at > now()
     and lat between v_lat - 0.005 and v_lat + 0.005 and lng between v_lng - 0.005 and v_lng + 0.005
     and (v_lugar.id is null or lugar_id = v_lugar.id)
     and dist_m(v_lat, v_lng, lat, lng) <= v_radio
   order by dist_m(v_lat, v_lng, lat, lng) limit 1;

  if v_id is not null then
    if exists (select 1 from report_authors where report_id = v_id and device_id = v_dev) then
      return v_id;                                         -- el mismo dispositivo no cuenta dos veces
    end if;
    update reports set n_reportes = n_reportes + 1, last_at = now(),
           expires_at = greatest(expires_at, v_created + make_interval(hours => v_hours)),
           extra = extra || coalesce(p_extra, '{}'::jsonb),
           note = coalesce(note, left(p_note, 140)),
           zona = coalesce(zona, v_zona),
           barrio = coalesce(barrio, v_zona),
           calle = coalesce(calle, nullif(left(trim(coalesce(p_calle,'')), 80), '')),
           localidad = coalesce(localidad, nullif(left(trim(coalesce(p_localidad,'')), 60), ''))
     where id = v_id;
  else
    -- Barrio: el registrado más cercano; si no hay, la zona que indica el informante
    insert into reports (category, lat, lng, accuracy_m, city, barrio, zona, calle, localidad, lugar_id, lugar_nombre, note, extra,
                         created_at, last_at, expires_at, oculto)
    values (p_category, v_lat, v_lng, p_accuracy, left(p_city, 60), coalesce(v_barrio, v_zona), v_zona,
            nullif(left(trim(coalesce(p_calle,'')), 80), ''), nullif(left(trim(coalesce(p_localidad,'')), 60), ''), v_lugar.id, v_lugar.nombre,
            left(p_note, 140), coalesce(p_extra, '{}'::jsonb), v_created, now(),
            v_created + make_interval(hours => v_hours), v_oculto)
    returning id into v_id;
  end if;

  insert into report_authors (report_id, device_id, lat_inf, lng_inf, accuracy, canal, zona)
  values (v_id, v_dev, p_lat_inf, p_lng_inf, p_accuracy, coalesce(p_canal, 'app'), v_zona);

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
  elsif p_category = 'agua_si' then                       -- v3.2: vuelve el agua → se cierran los cortes de agua cercanos
    update reports set expires_at = now() where category = 'agua' and expires_at > now()
       and lat between v_lat - 0.006 and v_lat + 0.006 and lng between v_lng - 0.006 and v_lng + 0.006
       and dist_m(v_lat, v_lng, lat, lng) <= 600;
  elsif p_category in ('cajero_si','cajero_no') then      -- el estado contrario del mismo cajero deja de valer
    update reports set expires_at = now()
     where category = case p_category when 'cajero_si' then 'cajero_no' else 'cajero_si' end
       and expires_at > now() and dist_m(v_lat, v_lng, lat, lng) <= 80;
  end if;

  return v_id;
end $$;

-- ---------- 12. Votar ----------
drop function if exists public.votar_reporte(uuid, uuid, smallint);
create or replace function public.votar_reporte(p_report uuid, p_device uuid, p_vote integer)
returns void language plpgsql security definer set search_path = public as $$
declare v_dev uuid := coalesce(auth.uid(), p_device);
begin
  if p_vote not in (-1, 1) then raise exception 'Voto no válido'; end if;
  if auth.uid() is null then raise exception 'NO_AUTH: inicie sesión'; end if;
  if exists (select 1 from report_authors where report_id = p_report and device_id = v_dev) then
    return;                                                -- nadie vota su propio reporte
  end if;
  insert into votes (report_id, device_id, vote) values (p_report, v_dev, p_vote) on conflict do nothing;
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

drop function if exists public.admin_reportes(integer);
create or replace function public.admin_reportes(p_horas integer default 48)
returns table (id uuid, category text, city text, barrio text, zona text, calle text, localidad text, accuracy_m int, lugar_nombre text, note text,
               n_reportes int, confirms int, denies int, oculto boolean, created_at timestamptz,
               expires_at timestamptz, lat double precision, lng double precision,
               score_min int, bloqueados int, canales text, informantes text)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select r.id, r.category, r.city, r.barrio, r.zona, r.calle, r.localidad, r.accuracy_m, r.lugar_nombre, r.note, r.n_reportes, r.confirms, r.denies,
         r.oculto, r.created_at, r.expires_at, r.lat, r.lng,
         min(d.score)::int, count(*) filter (where d.bloqueado)::int, string_agg(distinct a.canal, ','),
         string_agg(distinct nullif(trim(p.nombre || ' ' || p.apellidos || coalesce(' · ' || nullif(p.telefono,''), '')), ''), '; ')
    from reports r
    left join report_authors a on a.report_id = r.id
    left join devices d on d.device_id = a.device_id
    left join profiles p on p.user_id = a.device_id
   where r.created_at > now() - make_interval(hours => p_horas)
   group by r.id
   order by r.created_at desc
   limit 500;
end $$;

create or replace function public.admin_usuarios()
returns table (user_id uuid, nombre text, apellidos text, telefono text, ciudad text, email text,
               registrado timestamptz, confirmado boolean, reportes bigint, score int, bloqueado boolean)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select p.user_id, p.nombre, p.apellidos, p.telefono, p.ciudad, u.email::text, p.created_at,
         u.email_confirmed_at is not null,
         (select count(*) from report_authors a where a.device_id = p.user_id),
         coalesce(d.score, 0), coalesce(d.bloqueado, false)
    from profiles p join auth.users u on u.id = p.user_id
    left join devices d on d.device_id = p.user_id
   order by p.created_at desc limit 2000;
end $$;

create or replace function public.admin_bloquear_usuario(p_user uuid, p_bloquear boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  insert into devices (device_id, bloqueado) values (p_user, p_bloquear)
  on conflict (device_id) do update set bloqueado = excluded.bloqueado;
end $$;

-- Para el canal SMS: usuario registrado con ese teléfono (solo lo usa la función del servidor)
create or replace function public.usuario_por_telefono(p_tel text) returns uuid
language sql stable security definer set search_path = public as $$
  select user_id from profiles where telefono_norm = right(regexp_replace(p_tel, '\D', '', 'g'), 9)
   order by created_at limit 1
$$;

-- ---------- 15. Permisos ----------
revoke all on function public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text,text,text,text) from public, anon;
revoke all on function public.votar_reporte(uuid,uuid,integer) from public, anon;
revoke all on function public.guardar_suscripcion(text,text,text,jsonb,jsonb,text) from public, anon;
revoke all on function public.borrar_suscripcion(text) from public, anon;
revoke all on function public.admin_bloquear(uuid,boolean) from public, anon;
revoke all on function public.admin_reportes(integer) from public, anon;
revoke all on function public.admin_usuarios() from public, anon;
revoke all on function public.admin_bloquear_usuario(uuid,boolean) from public, anon;
revoke all on function public.usuario_por_telefono(text) from public, anon, authenticated;

-- v2.4: todo exige sesión iniciada (rol authenticated)
grant execute on function public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text,text,text,text) to authenticated;
grant execute on function public.votar_reporte(uuid,uuid,integer) to authenticated;
grant execute on function public.guardar_suscripcion(text,text,text,jsonb,jsonb,text) to authenticated;
grant execute on function public.borrar_suscripcion(text) to authenticated;
grant execute on function public.admin_bloquear(uuid,boolean) to authenticated;
grant execute on function public.admin_reportes(integer) to authenticated;
grant execute on function public.admin_usuarios() to authenticated;
grant execute on function public.admin_bloquear_usuario(uuid,boolean) to authenticated;
-- canal SMS (función del servidor con la clave de servicio)
grant execute on function public.enviar_reporte(text,double precision,double precision,double precision,double precision,integer,text,text,uuid,timestamptz,jsonb,text,text,text,text) to service_role;
grant execute on function public.usuario_por_telefono(text) to service_role;

revoke all on public.profiles, public.devices from anon;
grant select on public.reports, public.reports_activos, public.lugares, public.estadisticas, public.informe_reportes to anon, authenticated;
grant select, update on public.profiles to authenticated;
grant insert, update, delete on public.lugares to authenticated;
grant update on public.reports to authenticated;
grant select, update on public.devices to authenticated;
grant select on public.admins to authenticated;


-- =====================================================================
-- v2.5 · Organismos oficiales, avisos, respuestas, notificaciones,
--        gasolineras, denuncias, reputación e indicadores
-- =====================================================================

-- ---------- Gasolineras: horario y teléfono ----------
alter table public.lugares add column if not exists horario  text check (char_length(horario) <= 80);
alter table public.lugares add column if not exists telefono text check (char_length(telefono) <= 20);

-- ---------- Organismos verificados (SEGESA, Policía, Protección Civil, distribuidoras…) ----------
create table if not exists public.organismos (
  id         uuid primary key default gen_random_uuid(),
  nombre     text not null check (char_length(nombre) between 2 and 80),
  tipo       text not null default 'otro' check (tipo in ('electricidad','policia','proteccion_civil','combustible','agua','ayuntamiento','otro')),
  verificado boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.organismo_miembros (
  user_id      uuid primary key references auth.users(id) on delete cascade,
  organismo_id uuid not null references public.organismos(id) on delete cascade
);
create or replace function public.mi_organismo() returns uuid
language sql stable security definer set search_path = public as $$
  select m.organismo_id from organismo_miembros m join organismos o on o.id = m.organismo_id
   where m.user_id = auth.uid() and o.verificado
$$;

-- ---------- Avisos oficiales ----------
create table if not exists public.avisos (
  id           uuid primary key default gen_random_uuid(),
  organismo_id uuid not null references public.organismos(id) on delete cascade,
  categoria    text not null default 'general' check (categoria in ('general','policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua',
                     'agua_si','incendio','bache','semaforo','cajero_si','cajero_no','red','basura','farmacia','otro')),
  titulo       text not null check (char_length(titulo) between 3 and 100),
  texto        text not null default '' check (char_length(texto) <= 500),
  ciudad       text,
  lat          double precision,
  lng          double precision,
  radio_m      integer check (radio_m between 100 and 50000),
  inicio       timestamptz not null default now(),
  fin          timestamptz not null,
  created_by   uuid,
  created_at   timestamptz not null default now()
);
alter table public.avisos drop constraint if exists avisos_categoria_check;
alter table public.avisos add constraint avisos_categoria_check check (categoria in ('general','policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua',
                     'agua_si','incendio','bache','semaforo','cajero_si','cajero_no','red','basura','farmacia','otro'));
create index if not exists avisos_fin_idx on public.avisos (fin);
-- v4.0: tipos de publicación oficial: aviso, corte programado (luz, agua, red) y farmacia de guardia
alter table public.avisos add column if not exists tipo     text not null default 'aviso';
alter table public.avisos add column if not exists telefono text;
alter table public.avisos drop constraint if exists avisos_tipo_check;
alter table public.avisos add constraint avisos_tipo_check check (tipo in ('aviso','corte','guardia'));

-- ---------- Respuestas oficiales a reportes ----------
create table if not exists public.respuestas (
  id           uuid primary key default gen_random_uuid(),
  report_id    uuid not null references public.reports(id) on delete cascade,
  organismo_id uuid not null references public.organismos(id) on delete cascade,
  estado       text not null check (estado in ('recibido','en_curso','resuelto')),
  texto        text not null default '' check (char_length(texto) <= 280),
  created_at   timestamptz not null default now()
);
create index if not exists respuestas_rep_idx on public.respuestas (report_id, created_at desc);

-- ---------- Notificaciones al ciudadano ----------
create table if not exists public.notificaciones (
  id         bigserial primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  texto      text not null,
  report_id  uuid,
  leida      boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists notificaciones_user_idx on public.notificaciones (user_id, created_at desc);

-- ---------- Denuncias de reportes falsos ----------
create table if not exists public.denuncias (
  report_id  uuid not null references public.reports(id) on delete cascade,
  user_id    uuid not null,
  motivo     text not null default '' check (char_length(motivo) <= 200),
  estado     text not null default 'pendiente' check (estado in ('pendiente','revisada')),
  created_at timestamptz not null default now(),
  primary key (report_id, user_id)
);

-- ---------- Seguridad ----------
alter table public.organismos         enable row level security;
alter table public.organismo_miembros enable row level security;
alter table public.avisos             enable row level security;
alter table public.respuestas         enable row level security;
alter table public.notificaciones     enable row level security;
alter table public.denuncias          enable row level security;

drop policy if exists "leer organismos" on public.organismos;
create policy "leer organismos" on public.organismos for select to anon, authenticated using (verificado or public.is_admin());
drop policy if exists "admin organismos" on public.organismos;
create policy "admin organismos" on public.organismos for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin miembros" on public.organismo_miembros;
create policy "admin miembros" on public.organismo_miembros for all to authenticated using (public.is_admin() or user_id = auth.uid()) with check (public.is_admin());
drop policy if exists "leer avisos" on public.avisos;
create policy "leer avisos" on public.avisos for select to anon, authenticated using (true);
drop policy if exists "borrar avisos propios" on public.avisos;
create policy "borrar avisos propios" on public.avisos for delete to authenticated using (organismo_id = public.mi_organismo() or public.is_admin());
drop policy if exists "leer respuestas" on public.respuestas;
create policy "leer respuestas" on public.respuestas for select to anon, authenticated using (true);
drop policy if exists "mis notificaciones" on public.notificaciones;
create policy "mis notificaciones" on public.notificaciones for select to authenticated using (user_id = auth.uid());
drop policy if exists "leer mis notificaciones" on public.notificaciones;
create policy "leer mis notificaciones" on public.notificaciones for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "admin denuncias" on public.denuncias;
create policy "admin denuncias" on public.denuncias for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- Reportes activos con la última respuesta oficial ----------
drop view if exists public.reports_activos;
create view public.reports_activos with (security_invoker = true) as
  select r.id, r.category, r.lat, r.lng, r.accuracy_m, r.city, r.barrio, r.zona, r.lugar_id, r.lugar_nombre, r.note, r.extra,
         r.n_reportes, r.confirms, r.denies, r.created_at, r.last_at, r.expires_at,
         x.estado as resp_estado, x.texto as resp_texto, x.created_at as resp_at, o.nombre as resp_org
    from public.reports r
    left join lateral (select * from public.respuestas q where q.report_id = r.id order by q.created_at desc limit 1) x on true
    left join public.organismos o on o.id = x.organismo_id
   where r.expires_at > now()
     and r.denies < r.confirms + r.n_reportes + 2;

-- ---------- Avisos vigentes (con el nombre del organismo) ----------
drop view if exists public.avisos_vigentes;
create view public.avisos_vigentes with (security_invoker = true) as
  select a.*, o.nombre as organismo, o.tipo as organismo_tipo
    from public.avisos a join public.organismos o on o.id = a.organismo_id
   where o.verificado and a.fin > now() and a.inicio < now() + interval '7 days';

-- ---------- Fichas de gasolinera: estado según los reportes activos ----------
drop view if exists public.estaciones;
create view public.estaciones with (security_invoker = true) as
  select l.id, l.nombre, l.ciudad, l.lat, l.lng, l.horario, l.telefono,
         g.category as estado, g.extra, g.n_reportes, g.confirms, g.last_at
    from public.lugares l
    left join lateral (select * from public.reports r
                        where r.lugar_id = l.id and r.category in ('gas_si','gas_no') and not r.oculto and r.expires_at > now()
                        order by r.last_at desc limit 1) g on true
   where l.tipo = 'gasolinera' and l.activo;

-- ---------- Avisar a quienes reportaron ----------
create or replace function public.notificar_autores(p_report uuid, p_texto text) returns void
language sql security definer set search_path = public as $$
  insert into notificaciones (user_id, texto, report_id)
  select distinct a.device_id, p_texto, p_report from report_authors a
   where a.report_id = p_report and exists (select 1 from auth.users u where u.id = a.device_id)
$$;

create or replace function public.al_confirmarse() returns trigger
language plpgsql security definer set search_path = public as $$
declare n_old int := old.n_reportes + old.confirms; n_new int := new.n_reportes + new.confirms; nom text;
begin
  nom := case new.category when 'policia' then 'control en vía' when 'gas_si' then 'gasolinera con combustible'
    when 'gas_no' then 'gasolinera sin combustible' when 'apagon' then 'apagón' when 'luz' then 'vuelta de la luz'
    when 'robo' then 'robo' when 'accidente' then 'accidente' when 'via' then 'vía cortada' when 'agua' then 'corte de agua'
    when 'agua_si' then 'vuelta del agua' when 'incendio' then 'incendio' when 'bache' then 'bache u obra peligrosa'
    when 'semaforo' then 'semáforo averiado' when 'cajero_si' then 'cajero con dinero' when 'cajero_no' then 'cajero sin dinero'
    when 'red' then 'falta de red móvil' when 'basura' then 'basura acumulada' when 'farmacia' then 'farmacia de guardia'
    else 'incidente' end;
  if (n_old < 3 and n_new >= 3) or (n_old < 10 and n_new >= 10) then
    perform notificar_autores(new.id, format('Su reporte de %s en %s ya lo confirman %s personas. Gracias por avisar.', nom, coalesce(new.city,'su ciudad'), n_new));
  end if;
  return new;
end $$;
drop trigger if exists al_confirmarse on public.reports;
create trigger al_confirmarse after update of n_reportes, confirms on public.reports
  for each row execute function public.al_confirmarse();

-- ---------- Funciones para organismos ----------
drop function if exists public.publicar_aviso(text,text,text,text,double precision,double precision,integer,timestamptz,integer);
create or replace function public.publicar_aviso(p_categoria text, p_titulo text, p_texto text, p_ciudad text,
  p_lat double precision, p_lng double precision, p_radio integer, p_inicio timestamptz, p_horas integer,
  p_tipo text default 'aviso', p_telefono text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_org uuid := mi_organismo(); v_id uuid; v_tipo text := coalesce(p_tipo, 'aviso'); v_cat text := coalesce(p_categoria, 'general');
begin
  if v_org is null then raise exception 'NO_OFICIAL: su cuenta no pertenece a un organismo verificado'; end if;
  if p_horas is null or p_horas < 1 or p_horas > 720 then raise exception 'Duración no válida (1 a 720 horas)'; end if;
  if v_tipo not in ('aviso','corte','guardia') then raise exception 'Tipo de publicación no válido'; end if;
  if v_tipo = 'guardia' then
    if p_lat is null then raise exception 'La farmacia de guardia necesita su ubicación'; end if;
    v_cat := 'farmacia';
  elsif v_tipo = 'corte' and v_cat not in ('apagon','agua','red') then
    raise exception 'Un corte programado debe ser de luz, agua o red';
  end if;
  insert into avisos (organismo_id, categoria, titulo, texto, ciudad, lat, lng, radio_m, inicio, fin, created_by, tipo, telefono)
  values (v_org, v_cat, p_titulo, coalesce(p_texto,''), p_ciudad, p_lat, p_lng,
          case when p_lat is null then null when v_tipo = 'guardia' then 100 else coalesce(p_radio, 1000) end,
          coalesce(p_inicio, now()), coalesce(p_inicio, now()) + make_interval(hours => p_horas), auth.uid(),
          v_tipo, nullif(left(trim(coalesce(p_telefono,'')), 30), ''))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.responder_reporte(p_report uuid, p_estado text, p_texto text)
returns void language plpgsql security definer set search_path = public as $$
declare v_org uuid := mi_organismo(); v_nom text; v_cat text;
begin
  if v_org is null then raise exception 'NO_OFICIAL: su cuenta no pertenece a un organismo verificado'; end if;
  insert into respuestas (report_id, organismo_id, estado, texto) values (p_report, v_org, p_estado, coalesce(p_texto,''));
  select nombre into v_nom from organismos where id = v_org;
  select category into v_cat from reports where id = p_report;
  if p_estado = 'resuelto' then update reports set expires_at = now() where id = p_report; end if;
  perform notificar_autores(p_report, format('%s ha respondido a su reporte: %s%s', v_nom,
    case p_estado when 'recibido' then 'recibido' when 'en_curso' then 'en curso' else 'resuelto' end,
    case when coalesce(p_texto,'') = '' then '.' else ' — ' || p_texto end));
end $$;

-- ---------- Denunciar un reporte falso (5 denuncias lo ocultan hasta revisión) ----------
create or replace function public.denunciar_reporte(p_report uuid, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NO_AUTH: inicie sesión'; end if;
  insert into denuncias (report_id, user_id, motivo) values (p_report, auth.uid(), left(coalesce(p_motivo,''),200))
  on conflict do nothing;
  if (select count(*) from denuncias where report_id = p_report and estado = 'pendiente') >= 5 then
    update reports set oculto = true where id = p_report;
  end if;
end $$;

-- ---------- Mi reputación ----------
create or replace function public.mi_reputacion()
returns table (score int, reportes bigint, confirmaciones bigint, oficial text)
language sql stable security definer set search_path = public as $$
  select coalesce((select d.score from devices d where d.device_id = auth.uid()), 0),
         (select count(*) from report_authors a where a.device_id = auth.uid()),
         (select coalesce(sum(r.confirms + r.n_reportes - 1), 0) from reports r
            where r.id in (select a.report_id from report_authors a where a.device_id = auth.uid())),
         (select o.nombre from organismos o where o.id = mi_organismo())
$$;

-- ---------- Moderación ----------
create or replace function public.admin_denuncias()
returns table (report_id uuid, category text, city text, note text, oculto boolean, n int, motivos text, ultima timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select d.report_id, r.category, r.city, r.note, r.oculto, count(*)::int, string_agg(nullif(d.motivo,''), ' | '), max(d.created_at)
    from denuncias d join reports r on r.id = d.report_id
   where d.estado = 'pendiente' group by d.report_id, r.category, r.city, r.note, r.oculto order by max(d.created_at) desc;
end $$;

create or replace function public.admin_resolver_denuncias(p_report uuid, p_ocultar boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  update denuncias set estado = 'revisada' where report_id = p_report;
  update reports set oculto = p_ocultar where id = p_report;
end $$;

create or replace function public.admin_asignar_miembro(p_email text, p_organismo uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_user uuid;
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  select id into v_user from auth.users where lower(email) = lower(trim(p_email));
  if v_user is null then raise exception 'No existe ningún usuario registrado con ese correo'; end if;
  if p_organismo is null then delete from organismo_miembros where user_id = v_user; return 'quitado'; end if;
  insert into organismo_miembros (user_id, organismo_id) values (v_user, p_organismo)
  on conflict (user_id) do update set organismo_id = excluded.organismo_id;
  return 'asignado';
end $$;

create or replace function public.admin_miembros()
returns table (organismo_id uuid, organismo text, email text, nombre text)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query select o.id, o.nombre, u.email::text, trim(coalesce(p.nombre,'') || ' ' || coalesce(p.apellidos,''))
    from organismo_miembros m join organismos o on o.id = m.organismo_id join auth.users u on u.id = m.user_id
    left join profiles p on p.user_id = m.user_id order by o.nombre;
end $$;

-- Indicadores del servicio (piloto y seguimiento)
create or replace function public.admin_kpis()
returns table (usuarios bigint, nuevos_7d bigint, activos_7d bigint, reportes_hoy bigint, reportes_7d bigint,
               incidencias_7d bigint, min_primera_confirmacion numeric, pct_falsos_30d numeric,
               denuncias_pendientes bigint, avisos_vigentes bigint, respuestas_7d bigint)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query select
    (select count(*) from profiles),
    (select count(*) from profiles where created_at > now() - interval '7 days'),
    (select count(distinct device_id) from report_authors where created_at > now() - interval '7 days'),
    (select count(*) from report_authors where created_at > date_trunc('day', now() at time zone 'Africa/Malabo') at time zone 'Africa/Malabo'),
    (select count(*) from report_authors where created_at > now() - interval '7 days'),
    (select count(*) from reports where created_at > now() - interval '7 days'),
    (select round((percentile_cont(0.5) within group (order by extract(epoch from (c.primera - r.created_at)) / 60))::numeric, 1)
       from reports r join lateral (
         select least(
           (select min(v.created_at) from votes v where v.report_id = r.id and v.vote = 1),
           (select min(a.created_at) from report_authors a where a.report_id = r.id
             and a.created_at > (select min(a2.created_at) from report_authors a2 where a2.report_id = r.id))) as primera) c on true
      where r.created_at > now() - interval '30 days' and c.primera is not null),
    (select round(100.0 * count(*) filter (where oculto or denies >= confirms + n_reportes + 2) / nullif(count(*),0), 1)
       from reports where created_at > now() - interval '30 days'),
    (select count(distinct report_id) from denuncias where estado = 'pendiente'),
    (select count(*) from avisos where fin > now()),
    (select count(*) from respuestas where created_at > now() - interval '7 days');
end $$;

-- ---------- Canal USSD / SMS: consulta por ciudad (función del servidor) ----------
create or replace function public.resumen_ciudad(p_ciudad text)
returns table (category text, n bigint)
language sql stable security definer set search_path = public as $$
  select category, count(*) from reports
   where not oculto and expires_at > now() and city = p_ciudad
     and denies < confirms + n_reportes + 2
   group by category order by 2 desc
$$;

-- ---------- Permisos v2.5 ----------
revoke all on function public.publicar_aviso(text,text,text,text,double precision,double precision,integer,timestamptz,integer,text,text) from public, anon;
revoke all on function public.responder_reporte(uuid,text,text) from public, anon;
revoke all on function public.denunciar_reporte(uuid,text) from public, anon;
revoke all on function public.mi_reputacion() from public, anon;
revoke all on function public.admin_denuncias() from public, anon;
revoke all on function public.admin_resolver_denuncias(uuid,boolean) from public, anon;
revoke all on function public.admin_asignar_miembro(text,uuid) from public, anon;
revoke all on function public.admin_miembros() from public, anon;
revoke all on function public.admin_kpis() from public, anon;
revoke all on function public.notificar_autores(uuid,text) from public, anon, authenticated;
revoke all on function public.resumen_ciudad(text) from public, anon, authenticated;
grant execute on function public.publicar_aviso(text,text,text,text,double precision,double precision,integer,timestamptz,integer,text,text) to authenticated;
grant execute on function public.responder_reporte(uuid,text,text) to authenticated;
grant execute on function public.denunciar_reporte(uuid,text) to authenticated;
grant execute on function public.mi_reputacion() to authenticated;
grant execute on function public.admin_denuncias() to authenticated;
grant execute on function public.admin_resolver_denuncias(uuid,boolean) to authenticated;
grant execute on function public.admin_asignar_miembro(text,uuid) to authenticated;
grant execute on function public.admin_miembros() to authenticated;
grant execute on function public.admin_kpis() to authenticated;
grant execute on function public.resumen_ciudad(text) to service_role;
grant select on public.reports_activos, public.avisos_vigentes, public.estaciones, public.avisos, public.respuestas, public.organismos to anon, authenticated;
grant select, update on public.notificaciones to authenticated;
grant select, insert, update, delete on public.organismos, public.organismo_miembros to authenticated;
grant delete on public.avisos to authenticated;
grant select, update on public.denuncias to authenticated;
grant usage, select on sequence public.notificaciones_id_seq to authenticated;

-- ---------- 16. Tiempo real ----------
do $$ begin
  alter publication supabase_realtime add table public.reports;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.avisos;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.respuestas;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.notificaciones;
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

-- =====================================================================
-- v3.2 · Buzón de sugerencias de mejora (gratuito, con o sin cuenta)
-- Los ciudadanos proponen mejoras, nuevas categorías o avisan de errores; todos pueden ver las
-- propuestas y apoyarlas con un voto; los moderadores responden y marcan su estado.
-- =====================================================================
create table if not exists public.sugerencias (
  id          uuid primary key default gen_random_uuid(),
  tipo        text not null default 'mejora' check (tipo in ('mejora','categoria','error','otro')),
  texto       text not null check (char_length(texto) between 10 and 1000),
  contacto    text check (char_length(contacto) <= 120),          -- opcional; solo lo ven los moderadores
  ciudad      text, idioma text, version text, plataforma text,
  user_id     uuid,                                               -- si tenía sesión
  device_id   uuid,
  estado      text not null default 'nueva' check (estado in ('nueva','estudio','planificada','hecha','descartada')),
  respuesta   text check (char_length(respuesta) <= 500),
  votos       integer not null default 0,
  oculta      boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists sugerencias_fecha_idx on public.sugerencias (created_at desc);
create table if not exists public.sugerencia_votos (
  sugerencia_id uuid not null references public.sugerencias(id) on delete cascade,
  device_id     uuid not null,
  created_at    timestamptz not null default now(),
  primary key (sugerencia_id, device_id)
);
alter table public.sugerencias      enable row level security;   -- sin políticas: solo mediante las funciones y la vista
alter table public.sugerencia_votos enable row level security;

-- Vista pública: sin contacto ni datos de quien la envió
drop view if exists public.sugerencias_publicas;
create view public.sugerencias_publicas as
  select id, tipo, texto, ciudad, estado, respuesta, votos, created_at, updated_at
    from public.sugerencias where not oculta;

create or replace function public.enviar_sugerencia(p_tipo text, p_texto text, p_contacto text default null,
  p_ciudad text default null, p_idioma text default null, p_version text default null, p_plataforma text default null,
  p_device uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_dev uuid := coalesce(auth.uid(), p_device); v_n int; v_id uuid;
begin
  if v_dev is null then raise exception 'Falta el identificador del dispositivo'; end if;
  if char_length(trim(coalesce(p_texto,''))) < 10 then raise exception 'SUG_CORTA: escriba al menos 10 caracteres'; end if;
  select count(*) into v_n from sugerencias where device_id = v_dev and created_at > now() - interval '24 hours';
  if v_n >= 5 then raise exception 'SUG_LIMITE: máximo 5 sugerencias al día'; end if;
  insert into sugerencias (tipo, texto, contacto, ciudad, idioma, version, plataforma, user_id, device_id)
  values (case when p_tipo in ('mejora','categoria','error','otro') then p_tipo else 'otro' end,
          left(trim(p_texto), 1000), nullif(left(trim(coalesce(p_contacto,'')), 120), ''), left(p_ciudad, 60),
          left(p_idioma, 5), left(p_version, 20), left(p_plataforma, 20), auth.uid(), v_dev)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.votar_sugerencia(p_id uuid, p_device uuid default null)
returns integer language plpgsql security definer set search_path = public as $$
declare v_dev uuid := coalesce(auth.uid(), p_device); v_n int;
begin
  if v_dev is null then raise exception 'Falta el identificador del dispositivo'; end if;
  insert into sugerencia_votos (sugerencia_id, device_id) values (p_id, v_dev) on conflict do nothing;
  get diagnostics v_n = row_count;
  if v_n > 0 then update sugerencias set votos = votos + 1 where id = p_id; end if;
  return (select votos from sugerencias where id = p_id);
end $$;

drop function if exists public.admin_sugerencias();
create or replace function public.admin_sugerencias()
returns table (id uuid, tipo text, texto text, contacto text, autor text, ciudad text, idioma text, version text,
               plataforma text, estado text, respuesta text, votos int, oculta boolean, created_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select s.id, s.tipo, s.texto, s.contacto,
         nullif(trim(coalesce(p.nombre,'') || ' ' || coalesce(p.apellidos,'') || coalesce(' · ' || nullif(p.telefono,''), '')), ''),
         s.ciudad, s.idioma, s.version, s.plataforma, s.estado, s.respuesta, s.votos, s.oculta, s.created_at
    from sugerencias s left join profiles p on p.user_id = s.user_id
   order by (s.estado = 'nueva') desc, s.votos desc, s.created_at desc
   limit 1000;
end $$;

create or replace function public.admin_actualizar_sugerencia(p_id uuid, p_estado text, p_respuesta text, p_oculta boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare v_user uuid; v_old text;
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  select user_id, coalesce(respuesta,'') into v_user, v_old from sugerencias where id = p_id;
  update sugerencias set estado = p_estado, respuesta = nullif(left(trim(coalesce(p_respuesta,'')), 500), ''),
         oculta = coalesce(p_oculta, false), updated_at = now()
   where id = p_id;
  -- Avisar a quien la envió (si tenía cuenta) cuando hay respuesta nueva
  if v_user is not null and coalesce(trim(p_respuesta),'') <> '' and trim(p_respuesta) <> v_old then
    insert into notificaciones (user_id, texto)
    values (v_user, 'Respuesta a su sugerencia de mejora: ' || left(trim(p_respuesta), 300));
  end if;
end $$;

revoke all on function public.enviar_sugerencia(text,text,text,text,text,text,text,uuid) from public;
revoke all on function public.votar_sugerencia(uuid,uuid) from public;
revoke all on function public.admin_sugerencias() from public, anon;
revoke all on function public.admin_actualizar_sugerencia(uuid,text,text,boolean) from public, anon;
grant execute on function public.enviar_sugerencia(text,text,text,text,text,text,text,uuid) to anon, authenticated;
grant execute on function public.votar_sugerencia(uuid,uuid) to anon, authenticated;
grant execute on function public.admin_sugerencias() to authenticated;
grant execute on function public.admin_actualizar_sugerencia(uuid,text,text,boolean) to authenticated;
grant select on public.sugerencias_publicas to anon, authenticated;

-- =====================================================================
-- v4.0 · A. Fotos y notas de voz en los reportes
-- Se guardan en un depósito privado («medios»). Nada se publica hasta que un moderador lo aprueba.
-- La ruta no contiene datos del autor: r/<id del reporte>/<nombre aleatorio>.<ext>
-- =====================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('medios', 'medios', false, 3145728,
        array['image/jpeg','image/webp','audio/webm','audio/mp4','audio/ogg','audio/mpeg','audio/aac'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                               allowed_mime_types = excluded.allowed_mime_types;

create table if not exists public.report_medios (
  id          uuid primary key default gen_random_uuid(),
  report_id   uuid not null references public.reports(id) on delete cascade,
  user_id     uuid,
  tipo        text not null check (tipo in ('foto','voz')),
  path        text not null unique check (path ~ '^r/[0-9a-f-]{36}/[A-Za-z0-9_-]{8,40}\.(jpg|webp|webm|m4a|mp4|ogg|mp3|aac)$'),
  duracion    integer check (duracion between 0 and 120),
  estado      text not null default 'pendiente' check (estado in ('pendiente','aprobado','rechazado')),
  created_at  timestamptz not null default now(),
  revisado_at timestamptz
);
create index if not exists report_medios_rep_idx on public.report_medios (report_id);
alter table public.report_medios enable row level security;
drop policy if exists "medios aprobados" on public.report_medios;
create policy "medios aprobados" on public.report_medios for select to anon, authenticated using (estado = 'aprobado');
revoke all on public.report_medios from anon, authenticated;
grant select (id, report_id, tipo, path, duracion, estado, created_at) on public.report_medios to anon, authenticated;

-- ¿Es la cuenta actual autora de ese reporte? (para poder adjuntarle archivos)
create or replace function public.es_autor(p_report uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from report_authors where report_id = p_report and device_id = auth.uid())
$$;
create or replace function public.medio_aprobado(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from report_medios where path = p_path and estado = 'aprobado')
$$;

drop policy if exists "egtr subir medios" on storage.objects;
create policy "egtr subir medios" on storage.objects for insert to authenticated
  with check (bucket_id = 'medios'
    and name ~ '^r/[0-9a-f-]{36}/[A-Za-z0-9_-]{8,40}\.(jpg|webp|webm|m4a|mp4|ogg|mp3|aac)$'
    and public.es_autor(split_part(name, '/', 2)::uuid));
drop policy if exists "egtr ver medios aprobados" on storage.objects;
create policy "egtr ver medios aprobados" on storage.objects for select to anon, authenticated
  using (bucket_id = 'medios' and public.medio_aprobado(name));
drop policy if exists "egtr moderar medios" on storage.objects;
create policy "egtr moderar medios" on storage.objects for all to authenticated
  using (bucket_id = 'medios' and public.is_admin()) with check (bucket_id = 'medios' and public.is_admin());

create or replace function public.adjuntar_medio(p_report uuid, p_tipo text, p_path text, p_duracion integer default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'NO_AUTH: inicie sesión'; end if;
  if not es_autor(p_report) then raise exception 'Solo quien reporta puede adjuntar archivos'; end if;
  if split_part(p_path, '/', 2) <> p_report::text then raise exception 'Ruta no válida'; end if;
  if (select count(*) from report_medios where report_id = p_report and user_id = auth.uid()) >= 2 then
    raise exception 'MEDIOS_LIMITE: máximo una foto y una nota de voz por reporte';
  end if;
  insert into report_medios (report_id, user_id, tipo, path, duracion)
  values (p_report, auth.uid(), p_tipo, p_path, p_duracion) returning id into v_id;
  return v_id;
end $$;

drop function if exists public.admin_medios(text);
create or replace function public.admin_medios(p_estado text default 'pendiente')
returns table (id uuid, report_id uuid, tipo text, path text, duracion int, estado text, created_at timestamptz,
               category text, city text, zona text, note text, autor text)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select m.id, m.report_id, m.tipo, m.path, m.duracion, m.estado, m.created_at, r.category, r.city, r.zona, r.note,
         nullif(trim(coalesce(p.nombre,'') || ' ' || coalesce(p.apellidos,'') || coalesce(' · ' || nullif(p.telefono,''), '')), '')
    from report_medios m join reports r on r.id = m.report_id left join profiles p on p.user_id = m.user_id
   where p_estado is null or m.estado = p_estado
   order by m.created_at desc limit 500;
end $$;

create or replace function public.admin_moderar_medio(p_id uuid, p_aprobar boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  update report_medios set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, revisado_at = now() where id = p_id;
end $$;

-- Reportes activos: ahora con sus fotos y notas de voz aprobadas
drop view if exists public.reports_activos;
create view public.reports_activos with (security_invoker = true) as
  select r.id, r.category, r.lat, r.lng, r.accuracy_m, r.city, r.barrio, r.zona, r.calle, r.localidad, r.lugar_id, r.lugar_nombre, r.note, r.extra,
         r.n_reportes, r.confirms, r.denies, r.created_at, r.last_at, r.expires_at,
         x.estado as resp_estado, x.texto as resp_texto, x.created_at as resp_at, o.nombre as resp_org,
         coalesce((select json_agg(json_build_object('t', m.tipo, 'p', m.path, 'd', m.duracion) order by m.created_at)
                     from public.report_medios m where m.report_id = r.id and m.estado = 'aprobado'), '[]'::json) as medios
    from public.reports r
    left join lateral (select * from public.respuestas q where q.report_id = r.id order by q.created_at desc limit 1) x on true
    left join public.organismos o on o.id = x.organismo_id
   where r.expires_at > now()
     and r.denies < r.confirms + r.n_reportes + 2;
grant select on public.reports_activos to anon, authenticated;

-- =====================================================================
-- v4.0 · B. Resumen diario de su ciudad por SMS o WhatsApp
-- Lo envía la función «resumen-diario» (Twilio), que se ejecuta cada hora con pg_cron (README, apartado I).
-- =====================================================================
create table if not exists public.resumen_subs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null unique,
  telefono    text not null check (telefono ~ '^\+?[0-9 ]{8,16}$'),
  ciudad      text not null,
  canal       text not null default 'sms' check (canal in ('sms','whatsapp')),
  hora        integer not null default 7 check (hora between 5 and 21),
  idioma      text not null default 'es',
  activo      boolean not null default true,
  ultimo_envio date,
  created_at  timestamptz not null default now()
);
alter table public.resumen_subs enable row level security;

create or replace function public.suscribir_resumen(p_telefono text, p_ciudad text, p_canal text, p_hora integer, p_idioma text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NO_AUTH: inicie sesión'; end if;
  insert into resumen_subs (user_id, telefono, ciudad, canal, hora, idioma, activo)
  values (auth.uid(), regexp_replace(trim(p_telefono), '[^0-9+]', '', 'g'), p_ciudad, coalesce(p_canal,'sms'), coalesce(p_hora,7), coalesce(p_idioma,'es'), true)
  on conflict (user_id) do update set telefono = excluded.telefono, ciudad = excluded.ciudad, canal = excluded.canal,
    hora = excluded.hora, idioma = excluded.idioma, activo = true;
end $$;
create or replace function public.baja_resumen() returns void
language sql security definer set search_path = public as $$
  update resumen_subs set activo = false where user_id = auth.uid()
$$;
drop function if exists public.mi_resumen();
create or replace function public.mi_resumen()
returns table (telefono text, ciudad text, canal text, hora int, activo boolean)
language sql stable security definer set search_path = public as $$
  select telefono, ciudad, canal, hora, activo from resumen_subs where user_id = auth.uid()
$$;
-- Para la función programada (service_role): a quién toca enviar ahora y qué contenido
drop function if exists public.resumenes_pendientes();
create or replace function public.resumenes_pendientes()
returns table (id uuid, telefono text, ciudad text, canal text, idioma text, resumen json, avisos json)
language sql stable security definer set search_path = public as $$
  select s.id, s.telefono, s.ciudad, s.canal, s.idioma,
         coalesce((select json_agg(json_build_object('c', x.category, 'n', x.n)) from resumen_ciudad(s.ciudad) x), '[]'),
         coalesce((select json_agg(json_build_object('t', a.titulo, 'tipo', a.tipo, 'o', o.nombre, 'i', a.inicio, 'f', a.fin) order by a.inicio)
                     from avisos a join organismos o on o.id = a.organismo_id
                    where o.verificado and a.ciudad = s.ciudad and a.fin > now() and a.inicio < now() + interval '24 hours'), '[]')
    from resumen_subs s
   where s.activo and s.hora = extract(hour from now() at time zone 'Africa/Malabo')::int
     and (s.ultimo_envio is null or s.ultimo_envio < (now() at time zone 'Africa/Malabo')::date)
$$;
create or replace function public.resumen_enviado(p_id uuid) returns void
language sql security definer set search_path = public as $$
  update resumen_subs set ultimo_envio = (now() at time zone 'Africa/Malabo')::date where id = p_id
$$;

-- =====================================================================
-- v4.0 · C. Lugares propuestos por los usuarios (gasolineras, barrios, farmacias, puntos de referencia)
-- =====================================================================
create table if not exists public.propuestas_lugares (
  id          uuid primary key default gen_random_uuid(),
  tipo        text not null check (tipo in ('gasolinera','barrio','farmacia','referencia')),
  nombre      text not null check (char_length(nombre) between 2 and 80),
  ciudad      text,
  lat         double precision not null,
  lng         double precision not null,
  detalle     text check (char_length(detalle) <= 200),
  user_id     uuid,
  estado      text not null default 'pendiente' check (estado in ('pendiente','aprobada','rechazada')),
  lugar_id    uuid,
  created_at  timestamptz not null default now(),
  revisado_at timestamptz
);
alter table public.propuestas_lugares enable row level security;

create or replace function public.proponer_lugar(p_tipo text, p_nombre text, p_ciudad text, p_lat double precision,
  p_lng double precision, p_detalle text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'NO_AUTH: inicie sesión'; end if;
  if (select count(*) from propuestas_lugares where user_id = auth.uid() and created_at > now() - interval '24 hours') >= 10 then
    raise exception 'PROP_LIMITE: máximo 10 propuestas al día';
  end if;
  if exists (select 1 from lugares where tipo = p_tipo and activo
              and lat between p_lat - 0.001 and p_lat + 0.001 and lng between p_lng - 0.001 and p_lng + 0.001
              and dist_m(lat, lng, p_lat, p_lng) <= 60) then
    raise exception 'YA_EXISTE: ese lugar ya está en el mapa';
  end if;
  insert into propuestas_lugares (tipo, nombre, ciudad, lat, lng, detalle, user_id)
  values (p_tipo, left(trim(p_nombre), 80), left(p_ciudad, 60), p_lat, p_lng, nullif(left(trim(coalesce(p_detalle,'')), 200), ''), auth.uid())
  returning id into v_id;
  return v_id;
end $$;

drop function if exists public.admin_propuestas(text);
create or replace function public.admin_propuestas(p_estado text default 'pendiente')
returns table (id uuid, tipo text, nombre text, ciudad text, lat double precision, lng double precision, detalle text,
               estado text, created_at timestamptz, autor text, cerca text)
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  return query
  select q.id, q.tipo, q.nombre, q.ciudad, q.lat, q.lng, q.detalle, q.estado, q.created_at,
         nullif(trim(coalesce(p.nombre,'') || ' ' || coalesce(p.apellidos,'')), ''),
         (select string_agg(l.nombre || ' (' || round(dist_m(l.lat, l.lng, q.lat, q.lng)) || ' m)', ', ')
            from lugares l where l.tipo = q.tipo and l.activo and dist_m(l.lat, l.lng, q.lat, q.lng) <= 300)
    from propuestas_lugares q left join profiles p on p.user_id = q.user_id
   where p_estado is null or q.estado = p_estado
   order by q.created_at desc limit 500;
end $$;

create or replace function public.admin_resolver_propuesta(p_id uuid, p_aprobar boolean, p_nombre text default null)
returns void language plpgsql security definer set search_path = public as $$
declare q propuestas_lugares%rowtype; v_lugar uuid;
begin
  if not is_admin() then raise exception 'No autorizado'; end if;
  select * into q from propuestas_lugares where id = p_id; if not found then raise exception 'No existe'; end if;
  if p_aprobar then
    insert into lugares (tipo, nombre, ciudad, lat, lng)
    values (q.tipo, coalesce(nullif(trim(p_nombre), ''), q.nombre), q.ciudad, q.lat, q.lng) returning id into v_lugar;
  end if;
  update propuestas_lugares set estado = case when p_aprobar then 'aprobada' else 'rechazada' end,
         lugar_id = v_lugar, revisado_at = now() where id = p_id;
  if q.user_id is not null then
    insert into notificaciones (user_id, texto)
    values (q.user_id, case when p_aprobar then format('Gracias: «%s» ya aparece en el mapa.', coalesce(nullif(trim(p_nombre), ''), q.nombre))
                            else format('Su propuesta «%s» no se ha añadido al mapa.', q.nombre) end);
  end if;
end $$;

-- ---------- Permisos v4.0 ----------
revoke all on function public.es_autor(uuid) from public;
revoke all on function public.medio_aprobado(text) from public;
revoke all on function public.adjuntar_medio(uuid,text,text,integer) from public, anon;
revoke all on function public.admin_medios(text) from public, anon;
revoke all on function public.admin_moderar_medio(uuid,boolean) from public, anon;
revoke all on function public.suscribir_resumen(text,text,text,integer,text) from public, anon;
revoke all on function public.baja_resumen() from public, anon;
revoke all on function public.mi_resumen() from public, anon;
revoke all on function public.resumenes_pendientes() from public, anon, authenticated;
revoke all on function public.resumen_enviado(uuid) from public, anon, authenticated;
revoke all on function public.proponer_lugar(text,text,text,double precision,double precision,text) from public, anon;
revoke all on function public.admin_propuestas(text) from public, anon;
revoke all on function public.admin_resolver_propuesta(uuid,boolean,text) from public, anon;
grant execute on function public.es_autor(uuid) to authenticated;
grant execute on function public.medio_aprobado(text) to anon, authenticated;
grant execute on function public.adjuntar_medio(uuid,text,text,integer) to authenticated;
grant execute on function public.admin_medios(text) to authenticated;
grant execute on function public.admin_moderar_medio(uuid,boolean) to authenticated;
grant execute on function public.suscribir_resumen(text,text,text,integer,text) to authenticated;
grant execute on function public.baja_resumen() to authenticated;
grant execute on function public.mi_resumen() to authenticated;
grant execute on function public.resumenes_pendientes() to service_role;
grant execute on function public.resumen_enviado(uuid) to service_role;
grant execute on function public.proponer_lugar(text,text,text,double precision,double precision,text) to authenticated;
grant execute on function public.admin_propuestas(text) to authenticated;
grant execute on function public.admin_resolver_propuesta(uuid,boolean,text) to authenticated;

-- ---------- 18. Dar permisos de moderador (después de crear el usuario en Authentication) ----------
-- insert into public.admins (user_id) select id from auth.users where email = 'su_correo@dominio' on conflict do nothing;
