// Says so when no database backup has arrived lately. The backup job alerts
// when it fails, but cannot when GitHub never starts it, so this runs on
// Cloudflare. A new Sentry issue reaches Telegram through sentry-telegram-alerts.
export default {
  async scheduled(controller, env) {
    const problem = await findProblem(env, controller.scheduledTime)
    if (problem) await report(env, problem, new Date(controller.scheduledTime))
    else console.log('backup is recent')
  },
}

export async function findProblem(env, now) {
  // The newest full dump itself, not latest.txt, which only names one.
  const newest = { uploaded: null, size: 0 }
  let cursor
  do {
    const page = await env.BACKUPS.list({ prefix: '20', cursor })
    for (const object of page.objects) {
      if (!object.key.includes('/backup-full-')) continue
      if (!newest.uploaded || object.uploaded > newest.uploaded) {
        newest.uploaded = object.uploaded
        newest.size = object.size
      }
    }
    cursor = page.truncated ? page.cursor : undefined
  } while (cursor)

  if (!newest.uploaded) return 'SOWND database backup: no backup found in storage'
  const hours = Math.floor((now - newest.uploaded.getTime()) / 3_600_000)
  if (hours >= Number(env.MAX_AGE_HOURS)) return `SOWND database backup MISSING: the newest is ${hours} hours old`
  if (newest.size < 1_000_000) return `SOWND database backup is too small: ${newest.size} bytes`
  return null
}

async function report(env, message, at) {
  const dsn = new URL(env.SENTRY_DSN)
  const event = {
    event_id: crypto.randomUUID().replaceAll('-', ''),
    timestamp: at.toISOString(),
    platform: 'javascript',
    level: 'fatal',
    environment: 'production',
    logger: 'backup-watch',
    message,
    // One issue per check: Telegram hears about new issues only, so a grouped
    // one would alert once and then stay quiet while backups stay missing.
    fingerprint: ['backup-watch', at.toISOString()],
  }
  const response = await fetch(`https://${dsn.host}/api${dsn.pathname}/store/?sentry_version=7&sentry_key=${dsn.username}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(event),
  })
  if (!response.ok) throw new Error(`Sentry refused the alert: ${response.status}`)
  console.error(message)
}
