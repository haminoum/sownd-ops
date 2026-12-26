# sownd-ops

Scheduled monitors for SOWND that must keep running even when the private
repos' Actions minutes are used up.

## Database backup

Daily `pg_dump` of the SOWND production database, 01:17 UTC (GitHub often
starts it hours late).

- Retention: daily backups for 30 days, plus the first of each month under
  `monthly/` for 12 months.
- Scope: the `public` schema. Supabase-managed schemas (`auth`, `storage`,
  `vault`, ...) are excluded.

## Missing-backup check

`backup-watch/` is a Cloudflare Worker, so it still speaks up when GitHub never
starts the backup. At 08:00 and 20:00 UTC it reads the newest full dump in
storage and opens a Sentry issue, which reaches Telegram, when that dump is 40
hours old or more. Deploy with `npx wrangler deploy` in that folder.

## Down or slow check

`site-watch/` is a Cloudflare Worker. Every 5 minutes it opens the website, the
web app and the creator app, and asks the database for the time. Every 30
minutes it also opens the two `/api/health` pages, and once an hour it runs the
website's booking test, `/api/health/e2e/booking`, and the web app's portal test,
`/api/health/e2e/portal`. A check that fails or is slow
4 times in a row, a minute apart, opens a Sentry issue, which reaches Telegram,
at most once per clock hour per check. It replaced BetterStack, which had been
paused since November 2026. Deploy with `npx wrangler deploy` in that folder;
it needs the secrets `SUPABASE_ANON_KEY` and `MONITORING_SECRET` (the web app's).

## Certificate expiry

Weekly check, Mondays 09:00 UTC, that the certificate serving the press kit
subdomains has more than 21 days left. Run it manually with
`threshold_days=9999` to force the alert and verify the wiring.

Both workflows alert Telegram on failure.
