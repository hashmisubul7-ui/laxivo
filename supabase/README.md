# LAXIVO backend foundation

This folder is the initial Supabase/PostgreSQL backend foundation for LAXIVO.

## What this migration creates

- Student profiles linked to Supabase Auth
- Flexible curriculum → subject → chapter → lesson content structure
- Student lesson progress, attempts, and study sessions
- Daily usage counters
- Subscription records and a one-time 7-day Pro trial claim on first account creation
- Private doubt-image storage bucket
- Row Level Security policies for student-owned records

## Important status

This is a database schema foundation only. It does **not** create a live Supabase project, connect the current GitHub Pages app, add real lessons, or enable payments.

## Before applying

1. A parent/guardian should help create and own the Supabase organization/project and review billing/privacy settings.
2. Create the project in the Mumbai region if available for the chosen account/plan.
3. Open the Supabase SQL Editor and run the migration in `migrations/202612070001_initial_schema.sql`.
4. Keep the service-role key secret. Never put it in `index.html`, GitHub Pages, or any public JavaScript.
5. Configure authentication providers and redirect URLs for the LAXIVO GitHub Pages domain before enabling sign-in.

## Content Engine migration

The additive content-engine migration is:
- `migrations/202612310001_content_engine.sql`

It adds canonical chapters and topics, curriculum mappings, structured reusable content blocks, a question bank, question-to-curriculum mappings, PDF template metadata, and generated-PDF metadata. It does not alter the existing profile, lesson, progress, subscription, or doubt tables.

Apply it only after the initial schema (and the profile sync change, if used) has been applied successfully:
1. Open Supabase Dashboard → SQL Editor.
2. Open `migrations/202612310001_content_engine.sql` in this repository.
3. Copy the full SQL into a new SQL Editor query and run it once.
4. Confirm the new tables appear under Database → Tables.

The migration enables Row Level Security. Authenticated students can read published content and ready PDF metadata. It deliberately creates no client-side write policies for content authoring or publishing. Those operations must later use trusted admin tooling. Do not put a service-role key in the website.

PDF file bytes are not stored in Supabase Storage by this design. The database stores metadata and a file URL; generated PDFs can initially be hosted as static files and moved to object storage/CDN when usage grows.

## Next implementation steps

1. Validate this schema in a fresh Supabase project.
2. Add a trusted server/API layer for trial eligibility, usage limits, subscription changes, and payment webhook verification.
3. Connect the existing LAXIVO profile/auth flow.
4. Import and publish real lesson-bank content.
5. Connect Today, Progress, tests, timetable, and doubt records.
6. Add payments only after guardian-led merchant/payment-gateway setup and end-to-end testing.

The database uses Row Level Security. Client users can read published lessons and only their own progress. A first-time account receives a seven-day Pro trial record at signup, with a separate one-time claim record. Subscription and usage records are intentionally not writable by the client; trusted server code must enforce trial expiry, quotas, and subscription changes. This migration does not yet implement the server-side enforcement layer or trial countdown UI.
