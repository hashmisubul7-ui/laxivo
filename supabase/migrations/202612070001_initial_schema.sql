-- LAXIVO initial backend schema
-- Apply this migration in the Supabase SQL Editor or with the Supabase CLI.
-- Keep the Supabase service-role key on trusted server infrastructure only.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  class_level text,
  board text,
  stream text,
  exam_goal text,
  syllabus_status text not null default 'in_progress'
    check (syllabus_status in ('in_progress','complete','practice_only')),
  timezone text not null default 'Asia/Kolkata',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.curricula (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  class_level text,
  board text,
  stream text,
  exam text,
  locale text not null default 'en',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  curriculum_id uuid references public.curricula(id) on delete cascade,
  title text not null,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (curriculum_id, title)
);

create table if not exists public.chapters (
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null references public.subjects(id) on delete cascade,
  title text not null,
  slug text not null,
  sort_order integer not null default 0,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  unique (subject_id, slug)
);

create table if not exists public.lessons (
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.chapters(id) on delete cascade,
  title text not null,
  lesson_type text not null default 'lesson'
    check (lesson_type in ('lesson','revision','practice','test')),
  content jsonb not null default '{}'::jsonb,
  estimated_minutes integer not null default 15 check (estimated_minutes between 1 and 600),
  version integer not null default 1,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.student_progress (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson_id uuid not null references public.lessons(id) on delete cascade,
  status text not null default 'not_started'
    check (status in ('not_started','in_progress','completed')),
  completion_percent integer not null default 0
    check (completion_percent between 0 and 100),
  last_position jsonb not null default '{}'::jsonb,
  started_at timestamptz,
  completed_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (user_id, lesson_id)
);

create table if not exists public.lesson_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  lesson_id uuid references public.lessons(id) on delete set null,
  score numeric(7,2),
  max_score numeric(7,2),
  answers jsonb not null default '[]'::jsonb,
  time_spent_seconds integer not null default 0 check (time_spent_seconds >= 0),
  attempted_at timestamptz not null default now()
);

create table if not exists public.study_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  subject_id uuid references public.subjects(id) on delete set null,
  lesson_id uuid references public.lessons(id) on delete set null,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  duration_seconds integer not null default 0 check (duration_seconds >= 0)
);

create table if not exists public.daily_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  usage_date date not null,
  normal_summaries integer not null default 0 check (normal_summaries >= 0),
  ad_summaries integer not null default 0 check (ad_summaries >= 0),
  doubts integer not null default 0 check (doubts >= 0),
  primary key (user_id, usage_date)
);

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  plan_code text not null default 'free'
    check (plan_code in ('free','pro')),
  status text not null default 'active'
    check (status in ('trialing','active','expired','cancelled','past_due')),
  trial_started_at timestamptz,
  trial_ends_at timestamptz,
  current_period_start timestamptz,
  current_period_end timestamptz,
  provider text,
  provider_subscription_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists subscriptions_user_status_idx
  on public.subscriptions(user_id, status);

-- A one-time trial claim is recorded separately so later subscription rows
-- cannot accidentally grant another trial to the same account.
create table if not exists public.trial_claims (
  user_id uuid primary key references auth.users(id) on delete cascade,
  claimed_at timestamptz not null default now(),
  trial_ends_at timestamptz not null
);

create table if not exists public.payment_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null,
  provider_event_id text not null,
  user_id uuid references auth.users(id) on delete set null,
  event_type text not null,
  verified boolean not null default false,
  payload jsonb not null default '{}'::jsonb,
  received_at timestamptz not null default now(),
  unique (provider, provider_event_id)
);

create table if not exists public.doubt_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  question_text text,
  image_path text,
  status text not null default 'open'
    check (status in ('open','answered','closed')),
  created_at timestamptz not null default now(),
  check (question_text is not null or image_path is not null)
);

create index if not exists student_progress_user_idx on public.student_progress(user_id);
create index if not exists lesson_attempts_user_date_idx on public.lesson_attempts(user_id, attempted_at desc);
create index if not exists study_sessions_user_date_idx on public.study_sessions(user_id, started_at desc);
create index if not exists lessons_chapter_published_idx on public.lessons(chapter_id, is_published);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at before update on public.profiles
for each row execute function public.set_updated_at();

drop trigger if exists lessons_set_updated_at on public.lessons;
create trigger lessons_set_updated_at before update on public.lessons
for each row execute function public.set_updated_at();

drop trigger if exists subscriptions_set_updated_at on public.subscriptions;
create trigger subscriptions_set_updated_at before update on public.subscriptions
for each row execute function public.set_updated_at();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''))
  on conflict (id) do nothing;

  -- Grant the first account-created trial once per auth user.
  insert into public.trial_claims (user_id, claimed_at, trial_ends_at)
  values (new.id, now(), now() + interval '7 days')
  on conflict (user_id) do nothing;

  if found then
    insert into public.subscriptions (
      user_id, plan_code, status, trial_started_at, trial_ends_at,
      current_period_start, current_period_end
    )
    values (
      new.id, 'pro', 'trialing', now(), now() + interval '7 days',
      now(), now() + interval '7 days'
    );
  else
    insert into public.subscriptions (user_id, plan_code, status)
    values (new.id, 'free', 'active');
  end if;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.curricula enable row level security;
alter table public.subjects enable row level security;
alter table public.chapters enable row level security;
alter table public.lessons enable row level security;
alter table public.student_progress enable row level security;
alter table public.lesson_attempts enable row level security;
alter table public.study_sessions enable row level security;
alter table public.daily_usage enable row level security;
alter table public.subscriptions enable row level security;
alter table public.trial_claims enable row level security;
alter table public.payment_events enable row level security;
alter table public.doubt_records enable row level security;

drop policy if exists "profiles_read_own" on public.profiles;
create policy "profiles_read_own" on public.profiles
for select to authenticated using (auth.uid() = id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "active_curricula_read" on public.curricula;
create policy "active_curricula_read" on public.curricula
for select to authenticated using (is_active = true);

drop policy if exists "subjects_read_authenticated" on public.subjects;
create policy "subjects_read_authenticated" on public.subjects
for select to authenticated using (
  exists (select 1 from public.curricula c where c.id = curriculum_id and c.is_active = true)
);

drop policy if exists "published_chapters_read" on public.chapters;
create policy "published_chapters_read" on public.chapters
for select to authenticated using (
  is_published = true and exists (
    select 1 from public.subjects s join public.curricula c on c.id = s.curriculum_id
    where s.id = subject_id and c.is_active = true
  )
);

drop policy if exists "published_lessons_read" on public.lessons;
create policy "published_lessons_read" on public.lessons
for select to authenticated using (
  is_published = true and exists (
    select 1 from public.chapters ch
    join public.subjects s on s.id = ch.subject_id
    join public.curricula c on c.id = s.curriculum_id
    where ch.id = chapter_id and ch.is_published = true and c.is_active = true
  )
);

drop policy if exists "progress_read_own" on public.student_progress;
create policy "progress_read_own" on public.student_progress
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "progress_insert_own" on public.student_progress;
create policy "progress_insert_own" on public.student_progress
for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "progress_update_own" on public.student_progress;
create policy "progress_update_own" on public.student_progress
for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "attempts_read_own" on public.lesson_attempts;
create policy "attempts_read_own" on public.lesson_attempts
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "attempts_insert_own" on public.lesson_attempts;
create policy "attempts_insert_own" on public.lesson_attempts
for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "sessions_read_own" on public.study_sessions;
create policy "sessions_read_own" on public.study_sessions
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "sessions_insert_own" on public.study_sessions;
create policy "sessions_insert_own" on public.study_sessions
for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "sessions_update_own" on public.study_sessions;
create policy "sessions_update_own" on public.study_sessions
for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "usage_read_own" on public.daily_usage;
create policy "usage_read_own" on public.daily_usage
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "subscriptions_read_own" on public.subscriptions;
create policy "subscriptions_read_own" on public.subscriptions
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "trial_claims_read_own" on public.trial_claims;
create policy "trial_claims_read_own" on public.trial_claims
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "doubts_read_own" on public.doubt_records;
create policy "doubts_read_own" on public.doubt_records
for select to authenticated using (auth.uid() = user_id);

drop policy if exists "doubts_insert_own" on public.doubt_records;
create policy "doubts_insert_own" on public.doubt_records
for insert to authenticated with check (auth.uid() = user_id);

-- No client policies are intentionally created for payment_events.
-- daily_usage and subscriptions are read-only to clients: trusted server
-- functions must enforce quotas, trial eligibility, and subscription changes.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('laxivo-doubt-images', 'laxivo-doubt-images', false, 8388608,
        array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "doubt_images_upload_own_folder" on storage.objects;
create policy "doubt_images_upload_own_folder" on storage.objects
for insert to authenticated
with check (
  bucket_id = 'laxivo-doubt-images'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "doubt_images_read_own_folder" on storage.objects;
create policy "doubt_images_read_own_folder" on storage.objects
for select to authenticated
using (
  bucket_id = 'laxivo-doubt-images'
  and (storage.foldername(name))[1] = auth.uid()::text
);
