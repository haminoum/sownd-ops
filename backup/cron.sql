-- Prints 4-cron.sql: the scheduled jobs. Load it only when going live.
SELECT format('SELECT cron.schedule(%L, %L, %L);', jobname, schedule, command)
FROM cron.job WHERE active ORDER BY jobid;
