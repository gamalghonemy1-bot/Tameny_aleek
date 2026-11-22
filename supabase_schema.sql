-- طمني عليك – المرحلة 1 (Supabase). نفّذه كاملاً في SQL Editor.
create extension if not exists pgcrypto with schema extensions;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  role text not null check (role in ('parent','child')),
  family_id uuid,
  created_at timestamptz not null default now()
);
create table public.families (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid not null unique references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.profiles
  add constraint profiles_family_fk foreign key (family_id) references public.families(id) on delete set null;
create table public.children (
  family_id uuid not null references public.families(id) on delete cascade,
  child_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  linked_at timestamptz not null default now(),
  primary key (family_id, child_id)
);
create index on public.children(child_id);
create table public.pairing_codes (
  code text primary key,
  family_id uuid not null references public.families(id) on delete cascade,
  parent_id uuid not null,
  used boolean not null default false,
  used_by uuid,
  expires_at timestamptz not null
);
create table public.join_attempts (
  user_id uuid not null,
  at timestamptz not null default now()
);
create index on public.join_attempts(user_id, at);

-- RLS: القراءة فقط للبيانات الخاصة، وكل الكتابة عبر دوال آمنة بالأسفل
alter table public.profiles enable row level security;
alter table public.families enable row level security;
alter table public.children enable row level security;
alter table public.pairing_codes enable row level security;
alter table public.join_attempts enable row level security;

create policy profiles_read on public.profiles for select to authenticated
  using (id = (select auth.uid()));
create policy families_read on public.families for select to authenticated
  using (parent_id = (select auth.uid()));
create policy children_read on public.children for select to authenticated
  using (child_id = (select auth.uid())
    or exists (select 1 from public.families f
               where f.id = children.family_id and f.parent_id = (select auth.uid())));
-- pairing_codes و join_attempts: بدون سياسات = لا وصول مباشر إطلاقاً

-- إنشاء الملف الشخصي (وعائلة لولي الأمر) تلقائياً عند التسجيل
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r text := coalesce(new.raw_user_meta_data->>'role', ''); fid uuid;
begin
  if r not in ('parent','child') then raise exception 'invalid role'; end if;
  if r = 'parent' then
    insert into public.families(parent_id) values (new.id) returning id into fid;
  end if;
  insert into public.profiles(id, name, role, family_id)
  values (new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'name'), ''), 'بدون اسم'), r, fid);
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- كود ربط من 8 رموز، صالح 15 دقيقة
create function public.create_pairing_code() returns text
language plpgsql security definer set search_path = '' as $$
declare fid uuid; c text; i int;
  chars text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  select id into fid from public.families where parent_id = auth.uid();
  if fid is null then raise exception 'not a parent'; end if;
  delete from public.pairing_codes where expires_at < now() - interval '1 day';
  loop
    c := '';
    for i in 1..8 loop
      c := c || substr(chars, 1 + (get_byte(extensions.gen_random_bytes(1), 0) % length(chars)), 1);
    end loop;
    begin
      insert into public.pairing_codes(code, family_id, parent_id, expires_at)
      values (c, fid, auth.uid(), now() + interval '15 minutes');
      return c;
    exception when unique_violation then null;
    end;
  end loop;
end $$;

-- ربط الابن (مع حد للمحاولات الخاطئة: 5 كل 10 دقائق)
create function public.join_family(p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); pc record; p record;
begin
  select * into p from public.profiles where id = me;
  if p.role is distinct from 'child' then return 'not_child'; end if;
  if (select count(*) from public.join_attempts
      where user_id = me and at > now() - interval '10 minutes') >= 5 then
    return 'locked';
  end if;
  select * into pc from public.pairing_codes where code = upper(trim(p_code)) for update;
  if not found or pc.used or pc.expires_at < now() then
    insert into public.join_attempts(user_id) values (me);
    return 'invalid';
  end if;
  delete from public.children where child_id = me and family_id <> pc.family_id;
  insert into public.children(family_id, child_id, name) values (pc.family_id, me, p.name)
    on conflict do nothing;
  update public.pairing_codes set used = true, used_by = me where code = pc.code;
  update public.profiles set family_id = pc.family_id where id = me;
  return 'ok';
end $$;

-- إلغاء الربط (ولي الأمر فقط)
create function public.unlink_child(p_child uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare fid uuid;
begin
  select id into fid from public.families where parent_id = auth.uid();
  if fid is null then raise exception 'not a parent'; end if;
  delete from public.children where family_id = fid and child_id = p_child;
  update public.profiles set family_id = null where id = p_child and family_id = fid;
end $$;

revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.create_pairing_code() from public, anon;
revoke execute on function public.join_family(text) from public, anon;
revoke execute on function public.unlink_child(uuid) from public, anon;
grant execute on function public.create_pairing_code() to authenticated;
grant execute on function public.join_family(text) to authenticated;
grant execute on function public.unlink_child(uuid) to authenticated;

-- التحديث الفوري (Realtime)
alter table public.children replica identity full;
alter publication supabase_realtime add table public.profiles, public.children;
