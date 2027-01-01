# App Attest test fixtures

These synthetic App Attest fixtures come from `node-app-attest` 1.0.1 and are
used only for adversarial verifier tests. The upstream package and fixtures are
MIT licensed. They contain no LifeBoard credentials, user identifiers, or
production key material.


# Retention pilot

Run the cross-language check from the repository root with Swift 6 and Node 24.
It needs no npm packages or credentials.

```sh
node --test Services/EVACloud/test/retention-crosscheck.mjs
```

The test compiles `RetentionScenario.swift` alongside the app's real reducer in
a temporary directory. It feeds only synthetic, content-free milestone DTOs to
the test contract, once after day 7 and once after restoring on day 31. No
fixture JSON is committed. The expected result is 36 distinct milestones and
36 ignored retries, including 10 starts, 6 first-session saves, 4 useful first
weeks and 2 day-seven returns. Four silent starts stay in the denominator.

Run the validation tests in a prepared npm workspace with the existing tools.

```sh
npm run test --workspace @lifeboard/eva-cloud -- test/retention-contract.test.ts
```

The test-only schema rejects extra fields, invalid name and age combinations,
malformed values and conflicting retries. Its deduplication map lasts only for
the fixture run. There is no new Worker route, production storage or upload.
These checks do not validate a deployed analytics service.
