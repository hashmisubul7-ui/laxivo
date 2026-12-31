-- LAXIVO Content Engine: additive schema for multi-curriculum, multi-exam content.
-- Safe to apply after the existing initial_schema.sql and profile_sync.sql.
-- Does not alter existing profiles, lessons, progress, subscriptions, or doubt records.
-- Apply in Supabase SQL Editor. Never expose the service-role key in client code.

begin;

-- Canonical chapter identities are independent of any one board or exam.
create table if not exists public.content_chapters (
  id uuid primary key default gen_random_uuid(),
  canonical_key text not null unique,
  title text not null,
  subject_name text not null,
  education_level text,
  default_language text not null default 'en',
  description text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.content_topics (
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.content_chapters(id) on delete cascade,
  canonical_key text not null,
  title text not null,
  description text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (chapter_id, canonical_key)
);

-- Maps a canonical chapter to an existing curriculum (e.g. CBSE Class 11,
-- NEET, JEE Main). Each curriculum can include the same chapter differently.
create table if not exists public.curriculum_chapter_mappings (
  id uuid primary key default gen_random_uuid(),
  curriculum_id uuid not null references public.curricula(id) on delete cascade,
  chapter_id uuid not null references public.content_chapters(id) on delete cascade,
  display_title text,
  syllabus_year text,
  coverage jsonb not null default '{}'::jsonb,
  learning_depth text,
  exam_pattern jsonb not null default '{}'::jsonb,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (curriculum_id, chapter_id, syllabus_year)
);

-- Reusable structured content. The JSON payload is typed by block_type;
-- locale is explicit so English can launch first and other languages can follow.
create table if not exists public.content_blocks (
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.content_chapters(id) on delete cascade,
  topic_id uuid references public.content_topics(id) on delete set null,
  block_type text not null check (block_type in (
    'overview','theory','definition','key_point','formula','diagram',
    'worked_example','practice_set','revision','reference'
  )),
  title text,
  locale text not null default 'en',
  content jsonb not null default '{}'::jsonb,
  version_no integer not null default 1 check (version_no > 0),
  status text not null default 'draft' check (status in (
    'draft','in_review','approved','published','archived'
  )),
  source_title text,
  source_url text,
  license_note text,
  created_by uuid references auth.users(id) on delete set null,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.question_bank (
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.content_chapters(id) on delete cascade,
  topic_id uuid references public.content_topics(id) on delete set null,
  question_type text not null default 'mcq' check (question_type in (
    'mcq','multiple_select','integer','numerical','short_answer',
    'long_answer','assertion_reason'
  )),
  difficulty text not null default 'moderate' check (difficulty in (
    'easy','moderate','hard','jee_main','jee_advanced','neet','board'
  )),
  locale text not null default 'en',
  prompt jsonb not null,
  options jsonb not null default '[]'::jsonb,
  answer jsonb not null,
  explanation jsonb not null default '{}'::jsonb,
  marks numeric(6,2),
  negative_marks numeric(6,2),
  source_title text,
  source_url text,
  license_note text,
  status text not null default 'draft' check (status in (
    'draft','in_review','approved','published','archived'
  )),
  version_no integer not null default 1 check (version_no > 0),
  created_by uuid references auth.users(id) on delete set null,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- A question can be suitable for more than one board/exam, with different
-- applicability metadata, without duplicating the question itself.
create table if not exists public.question_curriculum_mappings (
  question_id uuid not null references public.question_bank(id) on delete cascade,
  curriculum_id uuid not null references public.curricula(id) on delete cascade,
  applicability jsonb not null default '{}'::jsonb,
  primary key (question_id, curriculum_id)
);

create table if not exists public.pdf_templates (
  id uuid primary key default gen_random_uuid(),
  template_key text not null unique,
  title text not null,
  version_no integer not null default 1 check (version_no > 0),
  config jsonb not null default '{}'::jsonb,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Store metadata and an externally hosted file URL. PDF bytes are intentionally
-- not stored in Supabase Storage, keeping the free storage quota for app data.
create table if not exists public.generated_pdfs (
  id uuid primary key default gen_random_uuid(),
  curriculum_id uuid references public.curricula(id) on delete set null,
  chapter_id uuid not null references public.content_chapters(id) on delete cascade,
  template_id uuid references public.pdf_templates(id) on delete set null,
  locale text not null default 'en',
  syllabus_year text,
  content_version jsonb not null default '{}'::jsonb,
  file_url text,
  file_size_bytes bigint check (file_size_bytes is null or file_size_bytes >= 0),
  checksum text,
  status text not null default 'queued' check (status in (
    'queued','building','ready','failed','superseded'
  )),
  generated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists content_topics_chapter_order_idx
  on public.content_topics(chapter_id, sort_order);
create index if not exists curriculum_chapter_lookup_idx
  on public.curriculum_chapter_mappings(curriculum_id, is_active, sort_order);
create index if not exists content_blocks_publish_idx
  on public.content_blocks(chapter_id, topic_id, status, locale);
create index if not exists question_bank_lookup_idx
  on public.question_bank(chapter_id, topic_id, status, difficulty, locale);
create index if not exists question_curriculum_curriculum_idx
  on public.question_curriculum_mappings(curriculum_id);
create index if not exists generated_pdfs_lookup_idx
  on public.generated_pdfs(curriculum_id, chapter_id, status, locale);

-- Reuse the updated_at helper already installed by the initial schema.
drop trigger if exists content_chapters_set_updated_at on public.content_chapters;
create trigger content_chapters_set_updated_at before update on public.content_chapters
for each row execute function public.set_updated_at();

drop trigger if exists curriculum_chapter_mappings_set_updated_at on public.curriculum_chapter_mappings;
create trigger curriculum_chapter_mappings_set_updated_at before update on public.curriculum_chapter_mappings
for each row execute function public.set_updated_at();

drop trigger if exists content_blocks_set_updated_at on public.content_blocks;
create trigger content_blocks_set_updated_at before update on public.content_blocks
for each row execute function public.set_updated_at();

drop trigger if exists question_bank_set_updated_at on public.question_bank;
create trigger question_bank_set_updated_at before update on public.question_bank
for each row execute function public.set_updated_at();

drop trigger if exists pdf_templates_set_updated_at on public.pdf_templates;
create trigger pdf_templates_set_updated_at before update on public.pdf_templates
for each row execute function public.set_updated_at();

drop trigger if exists generated_pdfs_set_updated_at on public.generated_pdfs;
create trigger generated_pdfs_set_updated_at before update on public.generated_pdfs
for each row execute function public.set_updated_at();

-- RLS: students can read curriculum structure and published content only.
-- No client-side write policies are added. Content authoring/publishing must
-- happen through trusted admin tooling, never with a service key in the website.
alter table public.content_chapters enable row level security;
alter table public.content_topics enable row level security;
alter table public.curriculum_chapter_mappings enable row level security;
alter table public.content_blocks enable row level security;
alter table public.question_bank enable row level security;
alter table public.question_curriculum_mappings enable row level security;
alter table public.pdf_templates enable row level security;
alter table public.generated_pdfs enable row level security;

drop policy if exists "content_chapters_read_authenticated" on public.content_chapters;
create policy "content_chapters_read_authenticated" on public.content_chapters
for select to authenticated using (true);

drop policy if exists "content_topics_read_authenticated" on public.content_topics;
create policy "content_topics_read_authenticated" on public.content_topics
for select to authenticated using (true);

drop policy if exists "curriculum_chapter_mappings_read_active" on public.curriculum_chapter_mappings;
create policy "curriculum_chapter_mappings_read_active" on public.curriculum_chapter_mappings
for select to authenticated using (
  is_active and exists (
    select 1 from public.curricula c
    where c.id = curriculum_id and c.is_active = true
  )
);

drop policy if exists "content_blocks_read_published" on public.content_blocks;
create policy "content_blocks_read_published" on public.content_blocks
for select to authenticated using (status = 'published');

drop policy if exists "question_bank_read_published" on public.question_bank;
create policy "question_bank_read_published" on public.question_bank
for select to authenticated using (status = 'published');

drop policy if exists "question_curriculum_mappings_read_published" on public.question_curriculum_mappings;
create policy "question_curriculum_mappings_read_published" on public.question_curriculum_mappings
for select to authenticated using (
  exists (
    select 1 from public.question_bank q
    where q.id = question_id and q.status = 'published'
  )
);

drop policy if exists "pdf_templates_read_active" on public.pdf_templates;
create policy "pdf_templates_read_active" on public.pdf_templates
for select to authenticated using (is_active = true);

drop policy if exists "generated_pdfs_read_ready" on public.generated_pdfs;
create policy "generated_pdfs_read_ready" on public.generated_pdfs
for select to authenticated using (status = 'ready' and file_url is not null);

commit;
