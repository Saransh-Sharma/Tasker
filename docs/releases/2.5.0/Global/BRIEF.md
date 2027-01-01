# LifeBoard 2.5.0 · International storefront

- [x] Write separate listings in the language of each App Store locale.
- [x] Validate Apple field limits, region mapping, disclosure, screenshots and device coverage.
- [x] Check regional vocabulary, headline fit and an English-interface disclosure.
- [ ] Collect native-speaker review for each market.
- [ ] Upload to App Store Connect after sign-in and confirm the saved pages. Keep release manual.

## Authoring contract

One UTF-8 file per Apple shortcode, under listings/CODE.json. Use exactly the following keys.

```
{"name":"LifeBoard: ...","subtitle":"...","keywords":"...","promotional_text":"...","description":"...","release_notes":"...","interface":"...","screens":[["headline line 1","headline line 2","companion bubble"], ...]}
```

Name must include LifeBoard and a local planner or task term. Title and subtitle each at most 30 Unicode code points, distinct. The colon is fine in the official name. Keywords at most 100 UTF-8 bytes, ASCII commas without spaces around, relevant local words >2 characters each, avoid repeats from title, subtitle, brand and each other. No competitor names, rankings, free claims, medical promises or emojis. Promotional text max 170 characters. Description and release notes each max 4000. Plain text. Interface is one natural sentence in local language stating that the interface is English. It must occur verbatim in the first 230 characters of description, after a compelling short hook. Lead with a concrete moment. Make the reader feel understood. Give each locale a unique story opening and a practical benefit. About 450–900 characters or the local equivalent. No template filler, no long feature dump. No claims of translated UI or voice. No colons in prose. Keep it clear and short.

Show realistic everyday tasks in gaps between calendar events, deadlines independent of plans, focus minutes saved even if unfinished, habit check-ins, journal, layouts or the animated companion. Calendar access optional and read-only. Only mention AI in description if you explain that cloud needs internet and has limits and offline needs a compatible device and model download. Otherwise simply present the animated companion. 2.5.0 release notes should mention one or more of the 12 layouts, resizable widgets, personalized companion, 7/14/28-day progress, iPad journal, and a fix to a crash during background refresh. No guarantees. All copy original and idiomatic in its locale. Watch regional vocabulary and register.

Eight screenshot triples IN THIS ORDER. Each has two short lines for one headline (aim 10–16 letters per line, 6–9 CJK, up to 19 if necessary, keep both lines nonempty) and one short first-person companion comment or tip (aim 20–34 letters, max 44 incl spaces, fewer in CJK). Never fake translated UI. Captures in ../Sources/iPhone show a photographer planning a print for Dad and time together.

1. Home daily plan. Bubble about printing Dad’s photo.
2. Day calendar gap. Half an hour before lunch.
3. Habit history. A week of morning walks. Six checks in the image. Do not mention a streak or seven walks.
4. Focus timer. Can pause.
5. Journal. Save memory of a walk.
6. Week. Find time together.
7. Home layouts. 12 choices.
8. Animated companion. Shape and finish.

Respect languages where short keyword sizes or line sizes need more care. Use straight ASCII comma in keywords in every locale. Use native punctuation in other fields. Keep each file ready to review. No need to edit this brief.
