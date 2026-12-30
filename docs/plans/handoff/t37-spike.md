# T37 spike: medications from Apple Health

**Answer.** The API exists and is enough for a one-time import of the medicine list. It gives no schedule times, and doses cannot be written. No blocker found in the headers or our storage; the permission flow needs a device test.

Checked against Xcode 26.6 (17F113), iPhoneSimulator26.5.sdk: HealthKit headers and swiftinterface, HealthKitUI swiftinterface. No app code was written or compiled.
Grep: `grep -rli medication $(xcrun --sdk iphonesimulator --show-sdk-path)/System/Library/Frameworks/HealthKit.framework`

## Types and queries
All are iOS, watchOS, Mac Catalyst, macOS and visionOS 26.0. Our deployment target is 26.0, so no availability checks are needed.

| Name | What it is |
|---|---|
| `HKUserAnnotatedMedication` | One medicine on the person's list: `nickname?`, `isArchived`, `hasSchedule`, `medication` |
| `HKMedicationConcept` | `identifier`, `displayText`, `generalForm` (tablet, capsule, …), `relatedCodings` (RxNorm and others) |
| `HKHealthConceptIdentifier` | Opaque; exposes only `domain`. `NSSecureCoding`, stable across devices |
| `HKUserAnnotatedMedicationQueryDescriptor(predicate:limit:)` | Swift async, `result(for:) -> [HKUserAnnotatedMedication]`. Objective-C form: `HKUserAnnotatedMedicationQuery` |
| `HKMedicationDoseEvent` (an `HKSample`) | `medicationConceptIdentifier`, `scheduleType`, `scheduledDate?`, `scheduledDoseQuantity?`, `doseQuantity?`, `unit`, `logStatus` |
| `HKObjectType.userAnnotatedMedicationType()`, `.medicationDoseEventType()` | The object types |
| `HKQuery.predicateForUserAnnotatedMedications(isArchived:)`, `(hasSchedule:)`, `predicateForMedicationDoseEvent(…)` | Filters: status, scheduled date, concept |

## What can be read
- **Medication list:** yes, with nickname, form and archived state.
- **Dose events:** yes, through ordinary sample queries. Statuses: `taken`, `skipped`, `snoozed`, `notInteracted`, `notificationNotSent`, `notLogged`.
- **Schedules:** no. Only `hasSchedule` (a Bool) and the `scheduledDate` on dose events. Times could be guessed from past events; we should not guess.
- **Strength:** no field of its own. It may appear inside `displayText`; not verified.

## Authorization
- Per object: the person picks which medicines to share. `userAnnotatedMedicationType().requiresPerObjectAuthorization()` returned **true** and the dose event type **false** (small macOS 26 program run on this Mac).
- Request: `HKHealthStore.requestPerObjectReadAuthorization(for:predicate:)`, or HealthKitUI's `.healthDataAccessRequest(store:objectType:predicate:trigger:completion:)`.
- Keep the type out of `HealthKitTypeCatalog.readTypes()`, which feeds the ordinary request.
- The sheet appears on every request. Success means the sheet finished, not that access was given. Empty result copy: "No medications shared", never "Denied".
- From memory, not in the headers: sharing a medicine also shares its dose events. Test on a device.
- `NSHealthShareUsageDescription` names sleep, steps and workouts; it should also name medications. The HealthKit entitlement is present on iOS and deliberately absent on Catalyst, so hide the row there.

## Writing doses
No supported way. `HKMedicationDoseEvent`, `HKUserAnnotatedMedication` and `HKMedicationConcept` all mark `init` unavailable, and there is no builder. The plan is right.

## Mapping to our model
`LifeBoard/Features/Journal/Domain/LifeBoardPhaseIIModels.swift`

| Apple Health | Ours |
|---|---|
| `nickname ?? medication.displayText` | `MedicationDefinitionValue.name` |
| `generalForm` | `formRaw` |
| `isArchived` | `isArchived` (import only the active ones) |
| `identifier`, archived to base64 | `healthCorrelationID`: exists, stored, and nothing sets it today. Stable encoded bytes are unproven; otherwise compare decoded identifiers |
| not available | `dosageText`, `instructions`, dates, refill |
| not available | `MedicationScheduleValue` |
| dose event `taken`, `skipped`, `snoozed` | `MedicationEventStatus`, same names (later slice) |
| `notInteracted`, `notificationNotSent`, `notLogged` | nothing; never "skipped" |

## iCloud: already handled, keep it so
The medication entities are listed in both the `CloudSync` and `LocalOnly` Core Data configurations, but `LifeBoardPhaseIIPersistence.swift` reads and writes them only in the local store (`localStores(in:)`, `upsertLocal`) and refuses to save until the health privacy migration is validated. An import that goes through `saveMedication(_:)` therefore stays on the phone, as plan section B8 needs. Writing the entities any other way could reach iCloud. The import should also show an error when that migration check refuses the save.

## Smallest slice
"Import from Apple Health" on the medication screen, one time, started by the person:
1. System sheet, then one read of active medicines.
2. A list to review; medicines already linked are marked "Added". Nothing is saved until "Add 3".
3. Save name and form only, with no schedule and no reminder. The person sets times in our editor. Check first that a medicine with no schedule displays well; the composer always creates one today.
4. Receipt "3 medications added" with Undo.

No background delivery, observer, dose import, or dose advice. Names stay on the medication screen: notifications already say only "Medication" (`TrackReminderContent`), and widgets, search, logs, analytics and Eva must get none.

## Not verifiable on a simulator
Not tried here; expect to need an iPhone with real Health medications:
- the per-medicine sheet with real entries, and later changes to what is shared
- whether dose events follow a shared medicine
- what `displayText` holds, and RxNorm codings
- identifier stability across reinstall and devices
- real dose histories, and App Review's view

**Recommendation.** Test permission and identifiers on a device first, then build the slice.
