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

## Certificate expiry

Weekly check, Mondays 09:00 UTC, that the certificate serving the press kit
subdomains has more than 21 days left. Run it manually with
`threshold_days=9999` to force the alert and verify the wiring.

Both workflows alert Telegram on failure.
