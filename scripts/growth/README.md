# Background refresh regression

Run `python3 -B scripts/growth/check_background_refresh.py` on an Apple silicon Mac with Xcode 26. The default run exercises only the patch. It creates an optimized Swift 6 command-line executable in a temporary directory and removes it afterward. The fixture reads the adapter from `LifeBoard/AppDelegateBackgroundRefresh.swift` and the fake request from `LifeBoardTests/BackgroundRefreshIsolationTests.swift`. Keep the extraction markers current if those types move.

| Delivery | Expected completion |
| --- | --- |
| A serial background queue, as with the former nil queue | One success on the main actor |
| The requested main queue | One success |
| Background expiration before a late success and retry | One failure |
| 64 concurrent attempts to expire or complete | One result, whichever wins the lock |

For an **optional failure control** run `python3 -B scripts/growth/check_background_refresh.py --reproduce-original`. This additionally compiles a minimal model of the pre-fix callback and runs it in its own child process with core dumps disabled. The child is expected to terminate with SIGTRAP and macOS may record a local diagnostic. No personal app data is loaded. A different signal, a timeout or a normal return fails the check.

The old pattern passes a closure created inside a main-actor delegate to an Objective-C block parameter with no actor annotation. The scheduler delivers it on a background queue. Swift can assert executor isolation at entry, before the first statement. The replacement installs an expiration handler immediately and schedules dependency access on the main actor. Its completion gate releases the request under the lock and calls the system outside the lock.

The fixture exercises this boundary without launching LifeBoard, registering a system task or opening a store. The app tests in `LifeBoardTests/BackgroundRefreshIsolationTests.swift` cover the same handoff, early expiration and invalid task types. Before release, test both registrations under real iOS scheduling on cold and warm launches. Confirm saved work survives reopening. An operation already writing to storage may finish after expiration. Check that later stages are skipped and the system receives only one result.
