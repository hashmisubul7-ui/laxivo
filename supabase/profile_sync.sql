-- LAXIVO student profile cloud sync
-- Safe, additive change: preserves existing profile rows and other tables.
alter table public.profiles
  add column if not exists student_profile jsonb;

alter table public.profiles enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='profiles'
      and policyname='LAXIVO users can read own profile'
  ) then
    create policy "LAXIVO users can read own profile"
      on public.profiles for select to authenticated
      using (auth.uid() = id);
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='profiles'
      and policyname='LAXIVO users can insert own profile'
  ) then
    create policy "LAXIVO users can insert own profile"
      on public.profiles for insert to authenticated
      with check (auth.uid() = id);
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname='public' and tablename='profiles'
      and policyname='LAXIVO users can update own profile'
  ) then
    create policy "LAXIVO users can update own profile"
      on public.profiles for update to authenticated
      using (auth.uid() = id)
      with check (auth.uid() = id);
  end if;
end
$$;
