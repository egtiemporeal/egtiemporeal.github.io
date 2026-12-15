-- EG Tiempo Real — esquema para Supabase (PostgreSQL)
-- Ejecutar completo en: Supabase > SQL Editor > New query > Run

create extension if not exists pgcrypto;

-- 1. Reportes (públicos, SIN identificador del dispositivo)
create table if not exists public.reports (
  id          uuid primary key default gen_random_uuid(),
  category    text not null check (category in ('policia','gas_si','gas_no','apagon','luz','robo','accidente','via','agua')),
  lat         double precision not null check (lat between -1.70 and 4.00),   -- límites aproximados
  lng         double precision not null check (lng between 5.40 and 11.40),   -- de Guinea Ecuatorial
  accuracy_m  integer,
  city        text,
  note        text check (char_length(note) <= 140),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  confirms    integer not null default 0,
  denies      integer not null default 0
);
create index if not exists reports_expires_idx on public.reports (expires_at);
create index if not exists reports_geo_idx on public.reports (lat, lng);

-- 2. Autoría (privada: solo para límites anti-abuso; nunca se expone a la app)
create table if not exists public.report_authors (
  report_id uuid primary key references public.reports(id) on delete cascade,
  device_id uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists report_authors_dev_idx on public.report_authors (device_id, created_at);

-- 3. Votos (un voto por dispositivo y reporte)
create table if not exists public.votes (
  report_id uuid references public.reports(id) on delete cascade,
  device_id uuid not null,
  vote smallint not null check (vote in (-1,1)),
  created_at timestamptz not null default now(),
  primary key (report_id, device_id)
);

-- 4. Vista de reportes activos: no caducados y no desmentidos por la comunidad
create or replace view public.reports_activos with (security_invoker = true) as
  select * from public.reports
  where expires_at > now() and denies < confirms + 3;

-- 5. Seguridad: la app solo puede LEER reportes; escribe a través de funciones
alter table public.reports enable row level security;
alter table public.report_authors enable row level security;
alter table public.votes enable row level security;

drop policy if exists "leer reportes" on public.reports;
create policy "leer reportes" on public.reports for select to anon, authenticated using (true);
-- report_authors y votes: sin políticas => inaccesibles para anon

-- 6. Enviar reporte (vigencia por categoría + límite de 10 reportes/hora por dispositivo)
create or replace function public.enviar_reporte(
  p_category text, p_lat double precision, p_lng double precision, p_accuracy integer,
  p_city text, p_note text, p_device uuid, p_created timestamptz default now()
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_hours int; v_n int; v_created timestamptz;
begin
  select count(*) into v_n from report_authors
   where device_id = p_device and created_at > now() - interval '1 hour';
  if v_n >= 10 then raise exception 'LIMITE: demasiados reportes'; end if;

  if p_accuracy is not null and p_accuracy > 500 then raise exception 'GPS impreciso'; end if;

  -- un reporte encolado sin conexión conserva su hora, hasta 6 h atrás
  v_created := greatest(least(coalesce(p_created, now()), now()), now() - interval '6 hours');

  v_hours := case p_category
    when 'policia' then 2 when 'gas_si' then 6 when 'gas_no' then 6
    when 'apagon' then 12 when 'luz' then 3 when 'robo' then 24
    when 'accidente' then 3 when 'via' then 12 when 'agua' then 12 else 2 end;

  insert into reports (category, lat, lng, accuracy_m, city, note, created_at, expires_at)
  values (p_category, p_lat, p_lng, p_accuracy, left(p_city, 60), left(p_note, 140),
          v_created, v_created + make_interval(hours => v_hours))
  returning id into v_id;

  insert into report_authors (report_id, device_id) values (v_id, p_device);
  return v_id;
end $$;

-- 7. Votar "Sigue ahí" (+1) / "Ya no" (-1). Cada "sigue ahí" alarga la vigencia 1 h.
create or replace function public.votar_reporte(p_report uuid, p_device uuid, p_vote integer)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into votes (report_id, device_id, vote) values (p_report, p_device, p_vote)
  on conflict do nothing;
  if not found then return; end if;
  if p_vote = 1 then
    update reports set confirms = confirms + 1,
           expires_at = least(expires_at + interval '1 hour', now() + interval '24 hours')
     where id = p_report;
  else
    update reports set denies = denies + 1 where id = p_report;
  end if;
end $$;

revoke all on function public.enviar_reporte from public;
revoke all on function public.votar_reporte from public;
grant execute on function public.enviar_reporte to anon, authenticated;
grant execute on function public.votar_reporte to anon, authenticated;
grant select on public.reports, public.reports_activos to anon, authenticated;

-- 8. Tiempo real
do $$ begin
  alter publication supabase_realtime add table public.reports;
exception when duplicate_object then null; end $$;

-- 9. Limpieza: borrar reportes caducados hace más de 30 días (ejecutar a mano o con pg_cron)
-- delete from public.reports where expires_at < now() - interval '30 days';
