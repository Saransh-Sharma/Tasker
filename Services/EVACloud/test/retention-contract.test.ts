import { describe, expect, it } from 'vitest'
import { reconcile } from './fixtures/retention-contract.js'

const start = {
  schemaVersion: 1, name: 'start', startWeek: '2026-W53', entryBuild: '11',
  platform: 'iPhone', ageBucket: 'start', retryKey: 'DB10F0FE-68A7-4FB8-AC74-9276CA580C98',
}

describe('Local retention candidate contract', () => {
  it('rejects extra fields, missing fields, invalid values and impossible milestone pairs', () => {
    const invalid = [
      null, [], {}, { ...start, installationId: start.retryKey }, { ...start, text: 'private' },
      { ...start, schemaVersion: 2 }, { ...start, entryBuild: 'note' }, { ...start, platform: 'unknown' },
      { ...start, startWeek: '2027-W53' }, { ...start, retryKey: '42' },
      { ...start, name: 'firstCaptureSkipped' }, { ...start, name: 'usefulWeek', ageBucket: 'day7' },
      { ...start, name: 'constructor' }, { ...start, ageBucket: undefined },
    ]
    expect(reconcile([...invalid, start])).toEqual({
      accepted: 1, duplicates: 0, rejected: invalid.length, cohorts: { '2026-W53/11/iPhone': { start: 1 } },
    })
  })

  it('counts a retry once and rejects a reused key with conflicting data', () => {
    expect(reconcile([start, { ...start, retryKey: start.retryKey.toLowerCase() },
      { ...start, platform: 'iPad' }, { ...start, name: 'dayOne', ageBucket: 'day1' }])).toEqual({
      accepted: 1, duplicates: 1, rejected: 2, cohorts: { '2026-W53/11/iPhone': { start: 1 } },
    })
  })

  it('keeps cohorts isolated by week, entry build and platform', () => {
    const rows = [start, { ...start, entryBuild: '12' }, { ...start, platform: 'mac' },
      { ...start, startWeek: '2027-W01' }].map(row => ({ ...row, retryKey: crypto.randomUUID() }))
    expect(reconcile(rows).cohorts).toEqual({
      '2026-W53/11/iPhone': { start: 1 }, '2026-W53/12/iPhone': { start: 1 },
      '2026-W53/11/mac': { start: 1 }, '2027-W01/11/iPhone': { start: 1 },
    })
  })
})
