# Post-submission checks, December 28

These changes follow the 2.3.1 (9) submission. The submitted binary is unchanged.

## Guardrails

The original import scanner asked Swift for one parse tree per batch of 100 paths. A file move could change which imports the guard saw. The check now marks every input as primary, checks for missing trees and bounds each batch to 16 inputs. The host already links the transcription product. Only the module imports and dictation controller can import it directly in the host. Navigation and Track use the existing controller. Health storage, app persistence, simulator seeders and the composition root now own their respective dependencies. Journal draws its PDF on the main actor apart from the repository. The first regrouping excluded three app-only files inside Persistence. The code generation guard correctly rejected this on d1a3e9d9. The corrected layout keeps the entire Persistence tree package-owned, moves cross-feature invalidation into Sync/Data and keeps synthetic Home fixtures in Home/Data. The existing copy rule for the Core Data entity name follows the ledger out of RootTransition. Synthetic journal and planning examples use concrete language. These fixtures are for the disposable simulator only.

Home card source groups and private Eva day actions fit the existing directory limits. The isolation test enumerates nested preview sources. Changed file-size and launch entries follow the same files with the same limits. Independent product builds select the canonical workspace with its checked-in lock.

## Frozen contracts

Reconstructed the scanner output at the previous snapshot revision (29e7ab40), the branch point (27fd568) and this rendering branch. The first matched the old hashes. The latter two produced identical sorted contracts, including all six changes below. The new snapshot records changes already present on the base branch. No store, migration, routing or keychain code changes are required by the rendering work.

| Set | Counts | Compatibility review |
| --- | --- | --- |
| Storage | 573 → 588 | The legacy guest bootstrap key still has a read and removal path. Four temporary focus timer keys disappeared with the former focus use case. Persisted command sessions are now canonical. This comparison does not establish restoration of in-flight legacy timers. |
| Coding and raw values | 251 → 276 | Includes the V3 model additions and changed Insights tab labels. The lexical scan also captures UI strings. |
| Core Data names | 3,953 → 4,621 | All 668 additions belong to the Eva decision loop and habit progress versions. No old names dropped. |
| App group files | 8 → 9 | Added HabitAmountActionCommand.json. All previous names remain. |
| Deep links | 18 → 32 | Includes placeholders and comments. AppRouter still handles a bare habit ID as well as the newer habit form despite the missing literal prefix. |
| Router strings | 107 → 108 | Includes error copy and preset and start parameters. |

## Eva Cloud checks

A clean installation initially reported 22 audit findings including two critical findings. A forced dependency update failed worker compatibility checks. Migrating to the current Cloudflare Vitest plugin and a compatible Wrangler removed the need for those overrides. The clean install passed the audit with zero findings, 18 contract tests and 75 worker tests, type checking, lint, build, marketing verification and a staging dry run. No service was deployed. The marketing icon uses the existing 180-pixel app icon.
