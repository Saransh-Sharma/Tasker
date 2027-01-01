# LifeBoard for Mac and notification review

[Today in the menu bar](https://lifeboard-folio-review.feistypark.chatgpt.site/#compare/H01/mac/menu) · [Notification audit](https://lifeboard-folio-review.feistypark.chatgpt.site/#compare/F08/phone/alerts) · [Coverage](folio-test-results.md)

## Mac companion

The menu bar item lives in the running Mac app. Opening LifeBoard starts it by default. Use Settings → Look & feel to turn it off or on. It does not register a login item or a background service. Quitting the app removes the status item.

- [AppKit panel](../../LifeBoardMenuBar/MenuBar.swift) owns the status item, native popover, Return to save, Escape to dismiss, the options menu and accessibility announcements. The panel lists up to five open tasks. The header goes to Home. The arrow saves to Inbox and New task opens the full editor. An unsaved draft stays in memory between opens. A failed save keeps the draft. A successful save clears it only if the submitted text still matches.
- [Catalyst bridge](../../LifeBoard/LifeBoardMenuBarBridge.swift) loads the embedded plug-in and owns its lifecycle. Only Catalyst embeds this bundle. The bridge reads the existing planning repository, applies the Home projection and uses the existing Inbox capture service. It observes changes to tasks, focus, protected data, the day and the installation preference. It routes through the selected scene or waits for a new window. The full app handles Journal authorization.
- The isolated Catalyst run used an ad hoc signature, seeded local tasks and no cloud sync. The temporary harness opened the real panel, invoked the text field’s submit action, read the service receipt, removed and restored the menu, and opened Track. Reported count was six, with five visible. Standalone checks covered an empty day, long titles and protected content. Screenshots contain only the popover content.
- [ ] Test a signed build on an Intel Mac, an external display, a crowded menu bar, a hidden Dock and a second desktop. Verify Return, Escape, VoiceOver, interrupted saves, locking, a suspended session and closing all windows. Confirm that changing the preference in a second window toggles the same item. Verify full editor and task handoffs after reopening.

## Notification audit

The iPhone simulator passed 147 focused notification and settings tests across 22 suites, plus a separate tracker scheduling and cancellation check. The F08 settings walkthrough also passed. The catalog includes screenshots of notification settings on iPhone, iPad and Mac.

| Surface | Change or behavior retained | Remaining device check |
| --- | --- | --- |
| Setup and Settings | Distinguish unknown, denied, provisional, temporary, granted and retry states. Refresh on return from Settings. Keep the user’s choices while delivery is off. A blocked reminder can show a link to Notifications without replacing an Undo. | Revoke and restore permission in system settings while the editor is open. |
| Task reminders | Match alerts to the task, recompute date language after quiet hours and keep the original due time for snoozing. Preserve reminders on a failed completion. | Complete the same task from a phone and a Mac while offline. |
| Due soon | Order by deadline, then priority. Skip date-only tasks and expired delivery windows. A disabled explicit reminder cannot suppress a due alert. Recompute time remaining at the end of quiet hours. | Check crossing midnight and changing the time zone before delivery. |
| Earlier tasks and day review | Use one digest for multiple older tasks. Show only future starts in a delayed agenda. Skip a morning held into the next day. Route an overnight close to the original review. | Check a day boundary with daylight saving time and a manual system time change. |
| Snoozes | Replace the previous snooze for the same alert. Preserve the deadline and the evening task IDs. Avoid repeating a stale relative countdown. | Use a notification twice with the app suspended. |
| Habits and routines | Account for completed periods and scheduled time off. Give recurring reminders stable identifiers and group routine notifications. Keep the smaller habit option where configured. | Log on Watch and verify cancellation before the next reminder. |
| Trackers and medication | Migrate everyday trackers to a single trigger. Keep sensitive tracker labels generic. Keep medication names out of reminder text. Check valid scheduled days before generating a dose alert. | Verify lock screen previews and the three action destinations using test records. |
| Focus | Use the correct break duration, skip zero-length break prompts and clear obsolete alerts. Completing a linked task does not remove its active session alert. | Pause, resume, extend and finish on a locked device. Check AlarmKit fallback. |
| Fasting | Keep the timer notification generic. Replace pending requests on edits and remove obsolete requests when ending. | Shorten a running timer with the app in the background. |
| Delivery and tap routing | Silent and passive requests stay quiet in the foreground. A tap follows the intended window and can wait through onboarding. Prune expired deferred entries. | Check Notification Center, Focus modes, notification summaries, sounds and window restoration. |

The audit covers locally scheduled notifications. LifeBoard has no configured remote push provider in this checkout. The catalog shows in-app screens and documented behavior. No test alerts were sent to a real account. Hardware delivery and provider behavior remain separate release checks.
