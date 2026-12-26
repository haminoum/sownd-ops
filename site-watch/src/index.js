// Says so when SOWND is down or slow. A new Sentry issue reaches Telegram
// through sentry-telegram-alerts, as with backup-watch.
const TRIES = 4
const PAUSE_MS = 60_000

const LIGHT = [
  { name: 'website', url: 'https://www.sownd.studio/', slowMs: 8_000 },
  { name: 'web app', url: 'https://app.sownd.studio/', slowMs: 8_000 },
  { name: 'creator app', url: 'https://creator.sownd.studio/signin', slowMs: 8_000 },
  // Normally a quarter of a second. Reads no table, so a slow answer means the
  // database itself is struggling.
  { name: 'database', url: 'https://nzromtxtymfrjtorcfyk.supabase.co/rest/v1/rpc/get_server_time', slowMs: 3_000, headers: env => ({ apikey: env.SUPABASE_ANON_KEY }) },
]

// Each of these runs many queries. Every 10 minutes was once enough to cause
// the outages it reported, so they run every 30.
const FULL = [
  { name: 'website health check', url: 'https://www.sownd.studio/api/health', slowMs: 60_000 },
  { name: 'web app health check', url: 'https://app.sownd.studio/api/health', slowMs: 60_000 },
]

// Submits a booking to the monitoring artist and accepts it. It emails nobody
// and deletes its own bookings after a day.
const BOOKING = [{ name: 'booking test', url: 'https://www.sownd.studio/api/health/e2e/booking', slowMs: 60_000 }]

const PORTAL = [
  {
    name: 'booking portal test',
    url: 'https://app.sownd.studio/api/health/e2e/portal',
    slowMs: 60_000,
    headers: env => ({ Authorization: `Bearer ${env.MONITORING_SECRET}` }),
  },
]

export default {
  async scheduled(controller, env) {
    const at = new Date(controller.scheduledTime)
    const minute = at.getUTCMinutes()
    const checks = [...LIGHT, ...(minute % 30 === 12 ? FULL : []), ...(minute === 27 ? BOOKING : []), ...(minute === 57 ? PORTAL : [])]
    const results = await Promise.allSettled(checks.map(async check => {
      const problem = await findProblem(check, env)
      if (problem) await report(env, check.name, problem, at)
    }))
    const failed = results.find(result => result.status === 'rejected')
    if (failed) throw failed.reason
  },
}

// A problem counts only when every try hits one, so a short hiccup stays quiet.
export async function findProblem(check, env, pauseMs = PAUSE_MS) {
  let problem
  for (let i = 0; i < TRIES; i++) {
    if (i > 0) await new Promise(resolve => setTimeout(resolve, pauseMs))
    problem = await tryOnce(check, env)
    if (!problem) return null
    console.warn(problem)
  }
  return problem
}

async function tryOnce({ name, url, slowMs, headers }, env) {
  const started = Date.now()
  let response, body
  try {
    response = await fetch(url, {
      headers: { 'User-Agent': 'sownd-site-watch', ...headers?.(env) },
      signal: AbortSignal.timeout(Math.max(slowMs, 20_000)),
      cache: 'no-store',
    })
    body = await response.text()
  } catch (error) {
    return error.name === 'TimeoutError'
      ? `SOWND is not answering: ${name} gave no answer in ${Math.round((Date.now() - started) / 1000)} seconds`
      : `SOWND is down: ${name} cannot be reached`
  }
  if (!response.ok) {
    const broken = failingChecks(body)
    return broken ? `SOWND has a problem: ${name} says ${broken}` : `SOWND is down: ${name} answered with error ${response.status}`
  }
  const ms = Date.now() - started
  return ms > slowMs ? `SOWND is slow: ${name} took ${Math.round(ms / 1000)} seconds to answer` : null
}

function failingChecks(body) {
  try {
    const { checks, healthy } = JSON.parse(body)
    if (!checks) return healthy === false ? 'it failed' : ''
    return Object.entries(checks)
      .filter(([, check]) => !check.healthy)
      .map(([name]) => `${name} is failing`)
      .join(', ')
  } catch {
    return ''
  }
}

export async function report(env, source, message, at) {
  const dsn = new URL(env.SENTRY_DSN)
  const event = {
    event_id: crypto.randomUUID().replaceAll('-', ''),
    timestamp: at.toISOString(),
    platform: 'javascript',
    level: 'fatal',
    environment: 'production',
    logger: 'site-watch',
    message,
    // Telegram hears about new issues only, so a problem that lasts opens one
    // an hour instead of going quiet after the first.
    fingerprint: ['site-watch', source, at.toISOString().slice(0, 13)],
  }
  const response = await fetch(`https://${dsn.host}/api${dsn.pathname}/store/?sentry_version=7&sentry_key=${dsn.username}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(event),
  })
  if (!response.ok) throw new Error(`Sentry refused the alert: ${response.status}`)
}
