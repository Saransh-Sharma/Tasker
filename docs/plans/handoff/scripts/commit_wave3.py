import os, subprocess, tempfile, fnmatch, sys
R='/Users/saransh1337/Developer/Projects/Tasker/.claude/worktrees/lifeboard-next'
PBX='LifeBoard.xcodeproj/project.pbxproj'
os.chdir(R)
env=dict(os.environ, LANG='en_US.UTF-8', LC_ALL='en_US.UTF-8')
idx=tempfile.mktemp(prefix='idx'); ienv=dict(env, GIT_INDEX_FILE=idx)
def git(*a, e=env): return subprocess.run(['git',*a],env=e,capture_output=True,text=True,check=True).stdout
head=git('rev-parse','HEAD').strip()
git('read-tree',head,e=ienv)
changed={}
for l in git('status','--porcelain','-uall').splitlines():
    xy,rest=l[:2],l[3:]
    if 'R' in xy:
        old,new=rest.split(' -> '); changed[old.strip('"')]='D'; changed[new.strip('"')]='M'
    elif 'D' in xy and not os.path.exists(rest.strip('"')): changed[rest.strip('"')]='D'
    else: changed[rest.strip('"')]='M'
pending=dict(changed)
def mode(p):
    out=git('ls-tree',head,'--',p).strip()
    if out: return out.split()[0]
    return '100755' if os.access(p,os.X_OK) and not p.endswith(('.swift','.json','.md','.tsv','.ts','.py','.rb','.sha256')) else '100644'
parent=head
def commit(subject, body, pats):
    global parent
    files=[p for p in sorted(pending) if any(fnmatch.fnmatch(p,x) for x in pats)]
    if not files: print('SKIP (no files):',subject); return
    for p in files:
        if pending[p]=='D': git('update-index','--force-remove','--',p,e=ienv)
        else:
            sha=git('hash-object','-w',p).strip()
            git('update-index','--add','--cacheinfo',f'{mode(p)},{sha},{p}',e=ienv)
        del pending[p]
    tree=git('write-tree',e=ienv).strip()
    args=['commit-tree',tree,'-p',parent,'-m',subject]
    if body: args+=['-m',body]
    args+=['-m','Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>']
    parent=git(*args).strip()
    print(parent[:8],subject,f'({len(files)} files)')
F='LifeBoard/Features/'; T='LifeBoardTests/'; Fn='LifeBoard/Foundation/'; TS=T+'TestSupport/'; N=Fn+'Navigation/'
C=[
 ('Register the wave 3 sources and drop deleted ones','The project file for the flows that follow: 240 sources added, the old task detail screen, chat host and replaced habit and ritual views removed.',[PBX]),
 ('Start and close the day from one count, one list and one pinned button','D28-D30. Home, Start the day and Close the day count today\'s open tasks one way. Start the day preselects up to three must-dos in a fixed order; Close the day shows one line of facts, one leftover at a time and "All to Tomorrow" as one Undo. The evening follows the person\'s closing time, and midnight to 3 AM closes yesterday. The default closing time becomes 6 PM for people with no saved preference.',[F+'DailyLoop/*',T+'Ritual*',T+'DayOpen*',T+'DayClose*',T+'HomeDayRitual*',TS+'RitualTaskFixture.swift','Packages/LifeBoardDomain/Sources/LifeBoardDomain/Interfaces_NotificationServiceProtocol.swift']),
 ('Make today fit on one screen and ask on a task\'s third move','D31, D32. A slipping-day row needs no time blocks; the fit sheet updates as rows change, "Keep 1 instead" stages a lighter day, and everything applies as one receipt with one Undo. The third move of a task asks first in Make it fit, the Move sheet, repairs and Close the day.',[F+'Plan/Domain/Fit/*',F+'Plan/UI/Fit/*',F+'Plan/Data/MakeItFitReading.swift',F+'Plan/UI/PlanMinimumViableDayCard.swift',F+'Home/Adaptive/HomeOverrunRow.swift',F+'Tasks/Move/*',T+'SlippingDay*',T+'KeepOne*',T+'MakeItFit*',T+'MoveCount*']),
 ('Review and plan the week through one door','M31, M26. One card on Plan > Week reads "Review week" then "Plan week"; the review\'s focus is saved to next week\'s plan; summary lines open the records they count; lessons, rating, smallest version and protected time stay under More. The weekly workspace is split into files without behaviour change.',[F+'Weekly/*',F+'Plan/UI/PlanWeekSection.swift',T+'Weekly*',TS+'WeeklyFlow*']),
 ('Read more repeats, ranges and deadlines, and add several tasks with one Undo','D36, D38, D39. "every 3 days", "every Mon and Wed", "3-4pm", "by Friday" as a separate deadline, nth weekdays and "until"; a capitalised Tom stays a name; an end the model cannot store shows "No end date". Several lines become several tasks after one review; dictation gets chips and saves in place. Inbox keeps a plan beside a deadline.',[F+'Tasks/Domain/Capture*',F+'Tasks/Domain/Capture/*',F+'Tasks/Domain/TaskCapture*',F+'Tasks/Domain/PlannedSeries*',N+'Capture/*',N+'LifeThread*',N+'Composer*',Fn+'UniversalInputAdapters.swift',Fn+'LifeOSFoundationContracts.swift',F+'Plan/UI/Inbox/*',F+'Tasks/UI/ViewModels/AddTaskViewModel*',F+'Tasks/UI/AddTask*',T+'TaskCapture*',T+'Capture*',T+'Dictated*',T+'Inbox*']),
 ('Edit a task on one screen and persist cleared fields','D35. Values as wrapping chips, steps that reload from child tasks, the rest under More, and a reminder visible in edit mode. Clearing a reminder, estimate, repeat or note now saves for every caller. The unreachable task detail screen and its chat host are deleted.',[F+'Tasks/*',F+'Eva/ChatHostViewController.swift',F+'Eva/ChatContainerView.swift','LifeBoard/Persistence/*','Packages/LifeBoardUI/*','LifeBoard/DesignSystem/LifeBoardValueControls.swift',F+'Plan/Domain/TaskExecutionContracts*',T+'TaskEditor*']),
 ('Zoom the day canvas, name open time and show finished focus','D34, M30. Four hour heights by pinch or menu, an open-time sheet that saves before it closes, real-length drag ghosts, Anytime chips, and finished focus sessions as quiet blocks (rows in the agenda). Includes the Plan retest fixes.',[F+'Plan/*',T+'Plan*',T+'FreeWindow*']),
 ('Carry focus minutes to the task and end Live Activities cleanly','M30. Ending a session re-sums the task\'s focused time from all its sessions; an untimed activity ends at the system limit; a paused Pomodoro stops counting; the finish receipt clears the dock and Close returns to where the session started.',[F+'Focus/*','LifeBoardWidgets/FocusLiveActivity*',T+'Focus*']),
 ('Draw Eva\'s consent from one list, show what each answer used and let memories expire','M27-M29. Chat, Settings and onboarding read one disclosure list, and a test fails when a route sends a category it does not name. The fuller list is a new revision, so everyone is asked once more. Typing a task no longer sends its title. Every answer keeps a receipt of what was sent.',[F+'Eva/*',F+'Onboarding/LifeWeave/LifeWeaveEvaActivation.swift',T+'Eva*']),
 ('Keep deleted journal entries for 30 days, filter the Library and add recordings to entries','M23-M25. Recently deleted survives a relaunch, is file-protected and hidden while the journal is locked. The Library filters by date, the calendar has a month picker and past days can be written for. "Add to entry" joins a recording to the latest entry.',[F+'Journal/*',Fn+'Receipts/*',T+'Journal*',TS+'JournalTestStore.swift',T+'DurableReceiptStoreTests.swift']),
 ('Answer reminders without opening the app and log habits from the widget','T28, T29, D33. Habit, medication, focus-end and evening notifications carry actions that are queued when the app is cold and applied once the store opens; snoozes survive a reconcile; "Move N to Tomorrow" skips third moves. Widget rings log, tap back and offer Undo.',['LifeBoard/Services/*','LifeBoardWidgets/*','Packages/LifeBoardContracts/*',T+'HabitNotification*',T+'Notification*',T+'HabitWidget*',T+'HabitAmountActionQueue*',T+'EveningNotification*']),
 ('Rebuild the habit editor and page, add pause and days off','T23-T27 and the ring, board and receipt retest fixes. "How often" and "how much" are stored apart; the editor has one frequency, one amount and one reminder; the habit page logs any day; pauses carry a resume date and silence reminders; the hold is timed from touch-down and gaps read "Not logged".',[F+'Habits/*','Packages/LifeBoardDomain/*','LifeBoard/DesignSystem/Habit*',T+'Habit*',TS+'Habit*']),
 ('Run routines on one screen, add a short version and remind at a set time','T31.',[F+'Track/UI/Routines/*',F+'Track/Domain/Routine*',F+'Track/UI/TrackFoundationStore+RoutineLiveActivity.swift',T+'Routine*']),
 ('Tighten the Track modules and show Areas as tiles','T30 and the Track, Insights and History retest fixes. One water sheet with Undo that also cancels a waiting Health write; one-tap mood from one store; "Last night" only for sleep ending today; fasting repeat and edit start; trackers logged in the row; meals per serving with blanks unknown; a first weight starts empty; goal progress typed directly; Apple Health stated in one line; starter items added one at a time.',[F+'Track/*',F+'Nutrition/*',F+'Health/*',F+'Wellness/*',Fn+'Insights/*',N+'Insights*',N+'FoundationTrackRoutes.swift',T+'Water*',T+'Mood*',T+'Sleep*',T+'Fasting*',T+'Tracker*',T+'Nutrition*',T+'Weight*',T+'Goal*',T+'HealthConnection*',T+'StarterPack*',T+'Track*',T+'RecordedLog*',T+'Insights*']),
 ('Rebuild Settings as nine rows with search, and advance onboarding on choice','M32, M33. One title, a fact on every row, privacy gathered in one place, engineer rows under Advanced; quiet hours says what it holds. Onboarding advances when an answer is chosen and offers one starter habit.',[F+'Settings/*',F+'Onboarding/*','scripts/scene_art/*',T+'Settings*',T+'LifeWeave*']),
 ('Name habits on welcome back, ease back in and seat the first task on Home','D40, D41 and the Home retest fixes: the header fits two lines, ritual counts agree, events ignore false midnights.',[F+'Home/*','LifeBoard/DesignSystem/HomeCards/*',T+'Home*',T+'WelcomeBack*',T+'EasingBack*']),
 ('Wire the wave 3 capabilities into the shell','Scene capabilities move to one file so sheets and chat rituals get the same set as their tab; routes for the weekly review, goals, rituals and focus return.',[Fn+'*','LifeBoard/*']),
 ('Update tests for the wave 3 screens','Unit tests whose expectations moved with the flows, and UI tests repointed at the new identifiers.',[T+'*','LifeBoardUITests/*']),
 ('Refresh the identifier, copy and contract snapshots for wave 3','Identifiers 1078 -> 1210 with the reviewed note; nine fixed copy lines pruned; frozen contracts gain two storage keys, one app-group file and one deep link, all additive.',['scripts/*']),
]
for s,b,p in C: commit(s,b,p)
print('UNASSIGNED:',sorted(pending))
open('/tmp/lifeboard-final-commit','w').write(parent)
print('final',parent)
