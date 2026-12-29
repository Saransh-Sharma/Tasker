Fifteen fixes to the places where LifeBoard lost, hid or miscounted what people did. Everything is behind the existing structure: no Core Data model change, no new dependency, no removed identifier.

## What people notice

| Before | After |
|---|---|
| A 120-day streak reads 27 on Home and 28 on the Board | One rule everywhere; two missed days are forgiven |
| Habit check-ins are deleted after 90 days, on every device | Kept forever; deleted days are restored once from the on-device log |
| "Let Eva read your journal" does nothing | Works, after asking once; respects the journal lock |
| "3 times a week" shows four misses a week | "2 of 3 this week" |
| A minimum can be set but does nothing | The small version keeps the day |
| A second widget tap replaces the first; late taps vanish | Every tap is kept and counts for its own day |
| "Buy milk today" is not on Home; moving a task rewrites its deadline | Home follows the planned day; deadlines ahead stay put |
| "Remind me…" is saved as words | Sets a real alert at that time |
| Focus ends silently, and a forgotten timer counts for hours | Always an alert; time stops at the plan; "Continue later" shows on Home |
| Tonight's dinner hides the next task all day | Events take the top card 30 minutes before |
| Track opens on Apple Health; Journal on an empty library | Track opens on today's habits; Journal on today, with the day's facts |
| Five tabs | Home, Plan, Track, Journal. Eva is in every header, Insights in Track |
| Coming back after a week opens on everything that slipped | "Welcome back": set older tasks aside in one tap, with Undo |

## Please look at

- **Synced data.** Upkeep no longer deletes habit occurrences (`MaintainOccurrencesUseCase`). `RestoreHabitHistoryUseCase` adds missing completed days once, with ids derived from the occurrence key so two devices agree. It writes completions only: a day it cannot account for is never synced as a miss, and a stored day is never changed.
- **Stored streaks change once.** The launch repair key moves to v2, so every habit is recounted with the shared rule.
- **Journal and the cloud.** An older "on" does not count as consent; the switch asks again and says where the text goes.
- **Moving a task.** A deadline still ahead is kept. One that is today or past moves with the task, because widgets, Watch and search still file tasks by deadline.
- **Screens that own their view model.** The habit board and library were handed a new view model on every redraw of the stack above them, which could leave the board empty. They now own it.

## Known gaps

- Home's top card shows "Start" at first, then can settle on "Open Plan" for the same task once the context card loads.
- The habit board's "This week" score still counts a weekly goal's off days, and days a habit is not scheduled, as not done.
- The Home timeline rows and the widget week cells still draw a weekly goal's off days as missed.
- Weekly goals start the week on the device's first weekday.
- Deleted days of a slip-only quit habit cannot be restored, because the log does not hold them.

## Testing

- Full unit suite on the merged master: 2,759 tests, 0 failures, 5 skipped.
- The repository's static checks pass, apart from `check-xcode-target-membership.sh`, which was not run to the end.
- The Watch app was not built locally: this Mac has no watchOS platform installed. CI needs to cover it.
- Checked by hand in the simulator against the old build: streaks, tabs, Track, Journal, the welcome-back card, "Remind me" (iOS holds the alert), the journal question and the small version.

## Not in this PR

Retiring XP.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
