// Test-only candidate contract. No route, stores, network calls or installation ID.
const ages = {
  start: 'start', activated: 'firstSession', firstMinute: 'firstSession',
  dayZero: 'day0', dayOne: 'day1', daySeven: 'day7',
  usefulWeek: 'week1', weekFour: 'week4', weekFourTwice: 'week4',
  activatedDayOne: 'day1', activatedDaySeven: 'day7',
} as const

const fields = ['schemaVersion', 'name', 'startWeek', 'entryBuild', 'platform', 'ageBucket', 'retryKey']
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i

function validWeek(week: string): boolean {
  if (!/^20\d\d-W(0[1-9]|[1-4]\d|5[0-3])$/.test(week)) return false
  if (!week.endsWith('53')) return true
  // A year has ISO week 53 if Thursday is the first or last day of that year.
  const year = Number(week.slice(0, 4))
  return [Date.UTC(year, 0, 1), Date.UTC(year, 11, 31)].some(day => new Date(day).getUTCDay() === 4)
}

function candidate(value: unknown) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return
  const row = value as Record<string, unknown>
  if (Object.keys(row).length !== fields.length || !fields.every(key => Object.hasOwn(row, key))) return
  const { name, startWeek, entryBuild, platform, ageBucket, retryKey } = row
  if (row.schemaVersion !== 1 || typeof name !== 'string' || !Object.hasOwn(ages, name) ||
      ageBucket !== ages[name as keyof typeof ages] ||
      typeof entryBuild !== 'string' || !/^\d{1,18}$/.test(entryBuild) ||
      typeof platform !== 'string' || !['iPhone', 'iPad', 'mac'].includes(platform) ||
      typeof startWeek !== 'string' || !validWeek(startWeek) ||
      typeof retryKey !== 'string' || !uuid.test(retryKey)) return
  return { name, group: [startWeek, entryBuild, platform].join('/'), key: retryKey.toLowerCase() }
}

export function reconcile(rows: unknown[]) {
  const seen = new Map<string, string>()
  const cohorts: Record<string, Record<string, number>> = {}
  let rejected = 0
  let duplicates = 0
  for (const value of rows) {
    const item = candidate(value)
    if (!item) { rejected++; continue }
    const { name, group, key } = item
    const signature = group + '/' + name
    if (seen.has(key)) {
      if (seen.get(key) === signature) duplicates++
      else rejected++
      continue
    }
    seen.set(key, signature)
    const totals = cohorts[group] ??= {}
    totals[name] = (totals[name] ?? 0) + 1
  }
  return { accepted: seen.size, duplicates, rejected, cohorts }
}
