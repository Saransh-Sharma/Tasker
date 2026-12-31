import { describe, expect, it } from 'vitest'
import corpus from '../eval/reply-rules-corpus.json'
import { replyRuleViolations } from '../tools/reply-rules.js'

describe('reply rules', () => {
  // The app runs the same corpus in LifeBoardTests/EvaReplyRulesTests.swift.
  it.each(corpus)('$name', ({ reply, numbers, askedForDetail, violations }) => {
    expect(replyRuleViolations(reply, numbers, askedForDetail)).toEqual(violations)
  })
})
