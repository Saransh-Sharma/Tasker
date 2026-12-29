/**
 * The reply rules as a check for the live eval.
 *
 * The app holds the same patterns in
 * LifeBoard/Features/Eva/Domain/EvaReplyRules.swift. Both are tested against
 * eval/reply-rules-corpus.json, so change them together.
 */
const sentenceLimit = 2

const evidenceID = /\s*\[[A-Z]{1,3}-[0-9A-Za-z]{4,}\]/gu
const lineMarker = /^[ \t]*(?:(?:[-*•>]|#{1,6}|\d{1,2}[.)])[ \t]+)+/gmu
const emphasis = /\*\*|__|`/gu
const quoted = /“[^”\n]*?([.!?…]?)”|"[^"\n]*?([.!?…]?)"/gu
const sentenceEnd = /(?<![aApP]\.[mM]|\b[DdMm]r|\bMrs|\bMs|\bSt|\bvs|\be\.g|\bi\.e)([.!?…]+[)\]’']*)[ \t]+(?!\p{Ll})/gu
const firstPerson = /^I(?=$|[\s,’'])/u
const opener = /^(?:(?:[Ss]ure|[Gg]reat)(?![\p{L}\p{N}])(?!\s(?!I(?:$|[\s’']))\p{Lu})|[Ii]t seems(?!\p{L}))/u
const offer = /\b(?:let me know|want me to|like me to|would you like (?:to|help|a|some)\b|happy to help|here to help|need anything|feel free to|(?:shall|should|can|could) I\b|I can also)|\banything else\?/iu
const number = /(?<![\p{L}\p{N}])(?:\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:[:.]\d+)*|(?:two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)(?![\p{L}\p{N}]))/giu

const numberWords = ['two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve']

function plainText(text: string): string {
  return text.replace(evidenceID, '').replace(lineMarker, '').replace(emphasis, '').trim()
}

function normalized(value: string): string {
  const word = numberWords.indexOf(value.toLowerCase())
  return word >= 0 ? String(word + 2) : value.replaceAll(',', '').replace(/^0+(?=\d)/u, '')
}

export function numbersIn(text: string): string[] {
  return [...new Set((plainText(text).match(number) ?? []).map(normalized))]
}

export function replyRuleViolations(reply: string, numbersInContext: string[], askedForDetail = false): string[] {
  const text = plainText(reply)
  const sentences = text
    .replace(quoted, 'Q$1$2')
    .replace(sentenceEnd, '$1\n')
    .split('\n')
    .filter((line) => /[\p{L}\p{N}]/u.test(line))
  const known = new Set(numbersInContext.map(normalized))
  const openerMatch = opener.exec(text)
  return [
    ...(!askedForDetail && sentences.length > sentenceLimit ? ['tooLong'] : []),
    ...(firstPerson.test(text) ? ['firstPerson'] : []),
    ...(openerMatch ? [`bannedOpener:${openerMatch[0]}`] : []),
    ...(offer.test(sentences.at(-1) ?? '') ? ['offerAtEnd'] : []),
    ...numbersIn(reply).filter((value) => !known.has(value)).map((value) => `unknownNumber:${value}`),
  ]
}
