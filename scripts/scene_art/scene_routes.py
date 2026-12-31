"""Simulator fixtures shared by capture and timing validation."""

expected = {root: (root, '') for root in ['home','eva','plan','insights','track']}
expected.update({key:('track',value) for key,value in dict(care='careLibrary',routines='routines',
    goals='goals',fasting='fasting',body='wellness',workout='wellness',sleep='wellness',movement='wellness',
    nutrition='nutrition',moment='lifeMoments',trackHistory='trackHistory',habitLibrary='habitLibrary',health='health').items()})
# First-run activation is now part of onboarding. Exercise it using
# LifeWeaveOnboardingUITests.testEvaDataUseIsOneTapFromReady. Opening the EVA
# tab directly would show the ordinary chat instead of an introductory page.
expected.update(evaHistory=('eva',''),capture=('home',''),journal=('home','journalSearch'),
    task=('home','taskDetail'),settings=('eva','settings'),week=('plan','planWeek'),weeklyReview=('plan','weeklyReview'),
    focusHistory=('plan','focusHistory'),dayOpen=('home','dayOpen'),dayClose=('home','dayClose'))
expected.update(planDay=('plan','planDay'), backlog=('plan','backlog'),
    weeklyPlanner=('plan','weeklyPlanner'), weeklyWorkspace=('plan','weeklyPlanningWorkspace'),
    habitBoard=('track','habitBoard'), healthInsight=('insights','healthInsight'),
    insightEvidence=('insights','insightEvidence'))
expected.update(tokens=('eva','tokenGallery'), reference=('eva','referenceDashboard'), project=('plan','project'),
    focus=('plan','focusSession'), notes=('home','notesLibrary'), reflection=('home','weeklyReflection'),
    missingJournalDay=('home','journalDay'), missingNote=('home','note'), missingFolder=('home','knowledgeFolder'),
    missingHabit=('track','habitDetail'), missingTracker=('track','trackerDetail'), missingGoal=('track','goal'),
    missingRoutine=('track','routine'))
for key in 'setupCenter planAndOrganize calendarAndHealth eva reminders lookAndFeel dataAndHelp lifeManagement llm chats models recovery notices calendar health privacyAndData help advanced evaCloud evaMemory evaChatData instructions'.split():
    expected['settings-'+key]=('eva','settingsDetail')

sustained = {"home", "eva"}
standard = {"track", "plan", "insights", "care", "settings-eva"}
dayparts = {
    "eva": "dawn", "track": "twilight", "insights": "goldenHour", "dayClose": "night:dark",
    "evaHistory": "night:dark", "settings-notices": "night:dark", "settings-recovery": "night:dark",
}


def variant(route):
    if route.startswith("settings-"):
        return route[9:]
    if route in {"movement", "body", "sleep", "workout"}:
        return route
    if route.startswith("missing"):
        return "missing"
    return {"healthInsight": "activity", "project": "seeded"}.get(route, "")


def duration(route):
    return 90 if route in sustained else 21 if route in standard else 12


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("seconds", type=int, choices=[12, 21, 90])
    parser.add_argument("--all", action="store_true", help="Include every route in a long sweep")
    args = parser.parse_args()
    print(" ".join(f"{scene}:{dayparts.get(scene, 'morning')}"
                   for scene in expected if args.all or duration(scene) == args.seconds))
