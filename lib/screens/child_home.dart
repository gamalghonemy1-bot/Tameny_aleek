create table public.sos_alerts (
  id uuid primary key,
  family_id uuid not null references public.families(id) on delete cascade,
  child_id uuid not null references auth.users(id) on delete cascade,
  child_name text not null default '',
  message text not null,
  lat double precision, lng double precision, accuracy double precision,
  photos text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on public.sos_alerts(family_id, created_at desc);
alter table public.sos_alerts enable row level security;
create policy sos_read on public.sos_alerts for select to authenticated
using (child_id = (select auth.uid())
  or exists (select 1 from public.families f where f.id = family_id and f.parent_id = (select auth.uid())));
grant select on public.sos_alerts to authenticated;

create function public.send_sos(p_id uuid, p_lat double precision, p_lng double precision, p_acc double precision)
returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); fid uuid; cname text;
begin
  select family_id into fid from public.children where child_id = me limit 1;
  if fid is null then raise exception 'not linked'; end if;
  select name into cname from public.profiles where id = me;
  insert into public.sos_alerts(id, family_id, child_id, child_name, message, lat, lng, accuracy)
  values (p_id, fid, me, coalesce(cname, ''), 'أنا بخير، محتاج التواصل معكم', p_lat, p_lng, p_acc)
  on conflict (id) do update
    set lat = coalesce(excluded.lat, public.sos_alerts.lat),
        lng = coalesce(excluded.lng, public.sos_alerts.lng),
        accuracy = coalesce(excluded.accuracy, public.sos_alerts.accuracy),
        updated_at = now()
    where public.sos_alerts.child_id = me;
end $$;

create function public.sos_add_photos(p_id uuid, p_photos text[])
returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if exists (select 1 from unnest(p_photos) x where x not like me::text || '/%') then
    raise exception 'bad path';
  end if;
  update public.sos_alerts set photos = p_photos, updated_at = now()
  where id = p_id and child_id = me;
end $$;

revoke execute on function public.send_sos(uuid, double precision, double precision, double precision) from public, anon;
revoke execute on function public.sos_add_photos(uuid, text[]) from public, anon;
grant execute on function public.send_sos(uuid, double precision, double precision, double precision) to authenticated;
grant execute on function public.sos_add_photos(uuid, text[]) to authenticated;

-- مخزن الصور (خاص): الابن يرفع في مجلده فقط، وولي الأمر يرى صور أبناء عائلته فقط
insert into storage.buckets (id, name, public) values ('sos-photos', 'sos-photos', false)
on conflict (id) do nothing;

create policy sos_upload on storage.objects for insert to authenticated
with check (bucket_id = 'sos-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy sos_read_obj on storage.objects for select to authenticated
using (bucket_id = 'sos-photos' and (
  (storage.foldername(name))[1] = (select auth.uid())::text
  or exists (select 1 from public.children c join public.families f on f.id = c.family_id
             where c.child_id::text = (storage.foldername(name))[1]
               and f.parent_id = (select auth.uid()))
));
