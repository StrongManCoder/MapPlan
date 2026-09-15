# MapPlanPro Camera Console

This is the Next.js admin project for the MapPlanPro camera master data.

## Local setup

1. Create a Supabase project and run `supabase/migrations/001_camera_positions.sql`.
2. Copy `.env.example` to `.env.local` and fill in the Supabase URL, anon key, and service role key.
3. Install dependencies and start the console:

```bash
npm install
npm run dev
```

4. Create the first administrator:

```bash
ADMIN_EMAIL=admin@example.com \
ADMIN_PASSWORD='use-a-long-random-password' \
npm run create:admin
```

## Data migration

Export the existing iOS database from the app, save the JSON file outside the repository, then run:

```bash
npm run import:cameras -- --file /absolute/path/cameras.json --dry-run
npm run import:cameras -- --file /absolute/path/cameras.json
```

The importer accepts the existing `MapPlanPro.camera_database` envelope, a plain camera array, or an object with a `data` array. It is repeatable and upserts by `source_id`.

You can also import from the console: the “导入 JSON” button on the dashboard opens `/dashboard/import`, a dedicated upload page that previews the file, runs the same import API, and shows a summary of the cloud data afterwards.

## Vercel

Set the Vercel project root directory to `admin/`. Add the variables from `.env.example` to Preview and Production separately. Never expose `SUPABASE_SERVICE_ROLE_KEY` as a `NEXT_PUBLIC_*` variable.

After deployment, add the chosen hostname to Vercel. In Cloudflare DNS, create a CNAME for the admin subdomain using the target Vercel gives you. Keep the record DNS-only while verifying the Vercel domain, then enable proxying only if it is needed.
