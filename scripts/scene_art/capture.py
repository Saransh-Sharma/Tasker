"""Record the same seeded app routes using an isolated iPhone simulator."""
from pathlib import Path
import os, time, subprocess, argparse, json, signal
from scene_routes import expected, variant
from scene_timing import delay_bins, peak_deltas, peak_intervals, peak_trace
parser = argparse.ArgumentParser()
parser.add_argument('udid')
parser.add_argument('output', type=Path)
parser.add_argument('shots', nargs='+', help='route[:phase[:appearance[:arrangement]]]')
parser.add_argument('--wait',type=float,default=7)
measurement = parser.add_mutually_exclusive_group()
measurement.add_argument('--motion',action='store_true')
measurement.add_argument('--measure-idle', choices=[12,21,65,90], type=int,
                         help='Read Metal milestones with no video recording or screenshots')
parser.add_argument('--minimum-idle-fps', type=float,
                    help='Require mean and every complete five-second idle interval to meet this rate')
parser.add_argument('--duration',type=float,default=6)
parser.add_argument('--fallback',action='store_true')
parser.add_argument('--observed', action='store_true', help='Check typed route parameters and actual sheet appearance')
parser.add_argument('--verify',action='store_true',help='Require fresh route and Metal receipts')
parser.add_argument('--text-size',default='UICTContentSizeCategoryL')
parser.add_argument('--language', default='en', help="Language of the disposable simulator fixture")
parser.add_argument('--locale', default='en_US')
parser.add_argument('--right-to-left', action='store_true',
                    help='Mirror layout even when the app falls back to English strings')
comfort = parser.add_mutually_exclusive_group()
comfort.add_argument('--reduced-transparency', action='store_true')
comfort.add_argument('--reduced-motion', action='store_true')
args = parser.parse_args()
args.verify = args.verify or args.observed or bool(args.measure_idle)
if args.minimum_idle_fps is not None and (not args.measure_idle or not 0 < args.minimum_idle_fps <= 120):
    parser.error('--minimum-idle-fps requires an idle measurement and a target in (0, 120]')
failures = []
if args.measure_idle and (args.fallback or args.reduced_motion):
    parser.error('Idle measurement needs the scene GPU')
if args.motion and args.reduced_motion:
    parser.error('Use still captures to check the Reduce Motion fallback')
composite = args.fallback or args.reduced_motion
for shot in args.shots:
    fields = shot.split(':')
    if fields[0] not in expected or len(fields)>4:
        parser.error('unknown scene '+shot)
    if len(fields)>1 and fields[1] not in ['morning','dawn','midday','goldenHour','twilight','night']:
        parser.error('unknown phase '+shot)
    if len(fields)>2 and fields[2] not in ['light','dark']:
        parser.error('unknown scheme '+shot)
    if len(fields)>2 and fields[2]=='dark' and (args.reduced_transparency or args.reduced_motion):
        parser.error('These accessibility fixture overrides select light appearance')

# Never let a dynamic alias such as "booted" point the destructive seed
# profile at the wrong workspace after a different simulator starts.
devices = json.loads(subprocess.check_output(
    ['xcrun', 'simctl', 'list', 'devices', 'available', '-j'], text=True))['devices']
matches = [device for runtime in devices.values() for device in runtime
           if device['udid'] == args.udid and device['state'] == 'Booted']
if len(matches) != 1 or not matches[0]['name'].startswith('LifeBoard Artwork '):
    parser.error("Expected the explicit UDID of a booted, disposable LifeBoard Artwork simulator")
args.output.mkdir(parents=True,exist_ok=True)
bundle = 'com.saransh1337.To-Do-List'
features = """LIFE_OS_FOUNDATION DASHBOARD_CUSTOMIZATION_V2 TRACKERS_V1 HEALTH_INTEGRATIONS_V1
JOURNAL_V1 KNOWLEDGE_NOTES_V1 PLANNING_CORE_V1 FOCUS_EXECUTION_V2 TRACK_FOUNDATIONS_V2
GOALS_ROUTINES_V1 CARE_MODULES_V2 LIFE_OS_UNIFIED_PRESENTATION_V2 PREMIUM_IA_V5
WELLNESS_CORE_V1 FASTING_V2 NUTRITION_V1 LIFE_MOMENTS_V1""".split()
def run(*command, **kw):
    subprocess.run(['xcrun','simctl',*command],check=True,**kw)
run('status_bar', args.udid, 'override','--time','9:41','--batteryLevel','100','--wifiBars','3','--cellularBars','4')
for item in args.shots:
    fields=item.split(':')
    route,phase,style,layout=fields+['home','morning','light','mixed'][len(fields):]
    appearance = ('reduced-motion' if args.reduced_motion else
                  'reduced-transparency' if args.reduced_transparency else style)
    dest=args.output/f'{route}-{phase}-{style}-{layout}.png'
    if dest.exists() or (args.measure_idle and dest.with_suffix('.json').exists()):raise FileExistsError(dest)
    env=dict(os.environ,SIMCTL_CHILD_PERFORMANCE_TEST='1',SIMCTL_CHILD_TZ='UTC',
             SIMCTL_CHILD_LIFEBOARD_EVIDENCE_ROUTE=route,SIMCTL_CHILD_LIFEBOARD_EVIDENCE_ARRANGEMENT=layout,
             SIMCTL_CHILD_LIFEBOARD_EVIDENCE_MOTION=str(int(bool(args.motion or args.measure_idle))))
    run('ui',args.udid,'appearance',style)
    startWall = time.time()
    run('launch','--terminate-running-process',args.udid,bundle,
        '-UI_TESTING','-RESET_APP_STATE','-SKIP_ONBOARDING','-DISABLE_CLOUD_SYNC',
        '-LIFEBOARD_PRODUCTION_EVIDENCE','-LIFEBOARD_TEST_SEED_ESTABLISHED_WORKSPACE',
        '-LIFEBOARD_TEST_EVA_ACTIVATION_COMPLETED',
        '-LIFEBOARD_CELESTIAL_PHASE='+phase,
        '-LIFEBOARD_ENABLE_HOME_LOOP_SPINE_V1' if layout == 'closed' else '-LIFEBOARD_DISABLE_HOME_LOOP_SPINE_V1','-LIFEBOARD_DISABLE_DAY_OPEN_COMMIT_V1',
        '-LIFEBOARD_ENABLE_DAY_CLOSE_V1' if route in ('dayOpen','dayClose') else '-LIFEBOARD_DISABLE_DAY_CLOSE_V1',
        '-AppleLanguages',f'({args.language})','-AppleLocale',args.locale,'-AppleInterfaceStyle',style.title(),
        '-UIPreferredContentSizeCategoryName',args.text_size,'-LIFEBOARD_VISUAL_APPEARANCE='+appearance,
        *(['-AppleTextDirection','YES','-NSForceRightToLeftWritingDirection','YES']
          if args.right_to_left else []),
        *(['-LIFEBOARD_DISABLE_SCENE_GPU'] if args.fallback else []),
        *['-LIFEBOARD_ENABLE_'+feature for feature in features],env=env)
    time.sleep(args.wait)
    container = Path(subprocess.check_output(['xcrun','simctl','get_app_container',args.udid,bundle,'data'],text=True).strip())
    cache = container/'Library/Caches'
    receipt = cache/'LifeBoard-route.json'
    frame = cache/'LifeBoard-frames.txt'
    fresh = lambda path: path.exists() and path.stat().st_mtime >= startWall
    if args.verify:
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline and (not fresh(receipt) or (not composite and not fresh(frame))):
            time.sleep(.25)
        if not fresh(receipt) or (not composite and not fresh(frame)):
            raise RuntimeError('No current rendering evidence for '+item)
    if fresh(receipt):
        report = json.loads(receipt.read_text())
        if report['requested'] != route or (report['root'],report['path']) != expected[route]:
            raise RuntimeError('Unexpected route '+str(report))
        if args.observed:
            if report.get('variant') != variant(route):
                raise RuntimeError('Incorrect route payload '+str(report))
            if report.get('requestedTier') != 'enhanced3D':
                raise RuntimeError('Unexpected default tier '+str(report))
            for kind in (['rendering','panel'] if route in ('capture','evaHistory') else ['rendering']):
                target = cache/f'LifeBoard-{kind}.txt'
                deadline = time.monotonic()+5
                while time.monotonic() < deadline and not fresh(target):
                    time.sleep(.12)
                if not fresh(target):
                    raise RuntimeError('Missing visible '+kind+' for '+item)
                value = target.read_text().split()
                report[kind] = ' '.join(value[:-1])
                if kind=='panel' and value[0] != route:
                    raise RuntimeError('Wrong sheet '+str(report))
                if kind=='rendering' and (value[0].lower()!='celestial'+phase.lower()+'background'
                        or (value[3] != ('composite' if composite else 'metal'))):
                    raise RuntimeError('Wrong render path '+str(report))
        if composite and fresh(frame):
            raise RuntimeError('Unexpected live GPU submission under fallback for '+item)
        if fresh(frame):
            report['firstFrame'] = frame.read_text()
            if args.verify and not report['firstFrame'].lower().startswith('celestial'+phase.lower()+'background '):
                raise RuntimeError('Incorrect phase '+str(report))
        if args.measure_idle:
            milestones=[]
            if 'firstFrame' not in report or 'interrupted=' in report['firstFrame']:
                raise RuntimeError(f"Missing or interrupted initial GPU sample for {item}")
            first = dict(part.split('=', 1) for part in report['firstFrame'].split() if '=' in part)
            session = first.get('session')
            if session:
                if not first.get('launch') or (args.observed and first.get('scene') != report['rendering'].split()[1]):
                    raise RuntimeError(f"Wrong first surface for {item}")
                if first.get('dark') != str(style == 'dark').lower():
                    raise RuntimeError(f"Wrong appearance for {item}")
                report['surface'] = {k: first[k] for k in ('scene','viewport','scale','dark')}
            deadline=time.monotonic()+args.measure_idle+15
            while time.monotonic()<deadline:
                fields=frame.read_text().split()
                if not fields or fields[0].lower()!='celestial'+phase.lower()+'background':
                    raise RuntimeError('Phase changed during measurement')
                info=dict(part.split('=',1) for part in fields if '=' in part)
                if session and any(first.get(k) != info.get(k) for k in
                                   ('scene', 'session', 'launch', 'pid', 'dark', 'viewport', 'scale')):
                    raise RuntimeError(f"Interrupted or mixed-surface measurement for {item}")
                if 'interrupted' in info:
                    raise RuntimeError(f"Renderer interrupted: {info['interrupted']}")
                t=float(info['elapsed'])
                if not milestones or t>milestones[-1]['seconds']:
                    milestones.append(dict(seconds=t,frames=int(info['frames']),size=fields[1]))
                if t >= args.measure_idle and int(info.get('marker',args.measure_idle)) >= args.measure_idle:
                    break
                time.sleep(.5)
            else:
                last_frame = frame.read_text() if fresh(frame) else 'none'
                raise RuntimeError(f'{item} did not reach {args.measure_idle}s. Latest receipt {last_frame}')
            last=milestones[-1]
            report.update(milestones=milestones,measuredWithoutRecording=True,
                          completionsPerSecond=round((last['frames']-1)/last['seconds'],2))
            if session:
                if info.get('lowPower') not in ('true', 'false'):
                    raise RuntimeError('Missing power state for '+item)
                report['surface'].update(marker=int(info['marker']), quality=info['quality'],
                    changes=int(info['changes']), thermal=int(info['thermal']), lowPower=info['lowPower']=='true')
            if 'source' in info:
                counts = [int(v) for v in info['fiveSecondCounts'].split(',')]
                elapsed = int(info['idleSeconds'])
                if elapsed != args.measure_idle - 7 or len(counts) != elapsed // 5:
                    raise RuntimeError('Incomplete steady-state evidence')
                mean = int(info['idleFrames']) / elapsed
                worst = min(counts) / 5
                report['idle'] = dict(source=info['source'],seconds=elapsed,frames=int(info['idleFrames']),
                    fps=round(mean,2),fiveSecondCounts=counts,worstFiveSecondFPS=worst,
                    reducedFrames=int(info['reducedFrames']),skippedBusy=int(info['skippedBusy']),
                    **{key:float(info[key]) for key in ('gapP95ms','maxGapMs','gpuP95ms','cpuPercent','maxDrawableMs')})
                if 'refreshedPoses' in info:
                    report['idle']['refreshedPoses'] = int(info['refreshedPoses'])
                if bins := delay_bins(info):
                    report['idle']['completionDelaysOver45ms'] = bins
                if trace := peak_trace(info):
                    report['idle']['peakUs'] = trace
                    report['idle']['peakIntervalsUs'] = peak_intervals(trace)
                    report['idle']['peakDeltasUs'] = peak_deltas(trace, info['source'])
                print(route,report['idle'],flush=True)
                if args.minimum_idle_fps and min(mean,worst) < args.minimum_idle_fps:
                    failures.append(item)
            else:
                print(route,report['completionsPerSecond'],'completions/s including startup',flush=True)
                if args.minimum_idle_fps:
                    failures.append(item)
        dest.with_suffix('.json').write_text(json.dumps(report,indent=2)+'\n')
    if args.measure_idle:continue
    run('io',args.udid,'screenshot',str(dest))
    if args.motion:
        movie = dest.with_suffix('.mp4')
        with subprocess.Popen(['xcrun','simctl','io',args.udid,'recordVideo','--codec=h264',str(movie)]) as video:
            try:
                start = time.monotonic()
                for mark in [5,15,19,21,25,45,62,64,65,90]:
                    if mark>=args.duration: break
                    time.sleep(max(0,start+mark-time.monotonic()))
                    run('io',args.udid,'screenshot',str(dest.with_name(dest.stem+f'-{mark}s.png')))
                time.sleep(max(0,start+args.duration-time.monotonic()))
            finally:
                if video.poll() is None:
                    video.send_signal(signal.SIGINT)
                code = video.wait(timeout=25)
            if code or not movie.exists() or movie.stat().st_size < 1024:
                raise RuntimeError(f'No usable recording for {item} (exit {code})')
        for kind in ['frames','glass']:
            file=cache/f'LifeBoard-{kind}.txt'
            if file.exists() and file.stat().st_mtime>startWall:
                dest.with_suffix('.'+kind+'.txt').write_text(file.read_text())


if failures:
    raise SystemExit('Idle target missed or missing evidence for ' + ', '.join(failures))
