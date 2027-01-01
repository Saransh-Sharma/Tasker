// Node 24 + Swift 6. Run separately from Vitest because the Worker sandbox
// cannot invoke the Swift compiler. Consume only the synthetic process output.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { reconcile } from './fixtures/retention-contract.ts'

test('Swift milestones match the local contract across ten starts and a day-31 retry', t => {
  const temp = mkdtempSync(join(tmpdir(), 'lifeboard-retention-'))
  t.after(() => rmSync(temp, { recursive: true, force: true }))
  const binary = join(temp, 'fixture')
  execFileSync('swiftc', [
    '-swift-version', '6', '../../../LifeBoard/Services/RetentionMilestones.swift',
    'fixtures/RetentionScenario.swift', '-o', binary,
  ], { cwd: import.meta.dirname })
  const [rows, replay] = JSON.parse(execFileSync(binary, { encoding: 'utf8' }))
  assert.deepEqual(replay, rows)
  assert.deepEqual(reconcile([...rows, ...replay]), {
    accepted: 36, duplicates: 36, rejected: 0,
    cohorts: {
      '2026-W53/11/iPhone': {
        start: 10, activated: 6, firstMinute: 6, dayZero: 6,
        usefulWeek: 4, daySeven: 2, activatedDaySeven: 2,
      },
    },
  })
  const first = rows[0]
  assert.equal(reconcile([{ ...first, taskID: 'private' }, { ...first, ageBucket: 'day7' }]).rejected, 2)
})
