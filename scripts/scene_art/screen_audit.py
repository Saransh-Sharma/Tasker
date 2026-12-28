"""Inventory screen declarations separately from observed screenshots."""
import collections, json, re
from pathlib import Path

root=Path("LifeBoard")
features=root/"Features"
out=Path('docs/design/blender/surfaces.json')
def cases(file):
    text=file.read_text().split('public enum ',1)[1].split('    public ',1)[0]
    return re.findall(r'^\s*case (\w+)', text, re.MULTILINE)
routes=cases(root/'Foundation/Navigation/AppRouter.swift')
settings=cases(features/'Settings/SettingsRootView+DetailRoute.swift')
assert len(routes)==39 and len(settings)==13,(len(routes),len(settings))
presentations=[]
for src in sorted(features.rglob('*.swift')):
    for n,line in enumerate(src.read_text().splitlines(),1):
        code=line.split('//')[0]
        for match in re.finditer(r'\.(sheet|fullScreenCover|popover|confirmationDialog)\s*[(\{]',code):
            presentations.append(dict(file=str(src),line=n,kind=match.group(1)))
assets=json.loads((out.parent/'runtime.json').read_text())['assets']
usage=collections.Counter()
for name in assets:
    if '/HomeCardScenes/' in name or '/AmbientSurfaces/' in name: role='Illustrations with paired lighting'
    elif '/CelestialAtmospheres/' in name: role='Landscape, wide fallback and celestial'
    elif '/LifeBoardJournal/' in name or '/Features/Journal/' in name: role='Journal illustrations in both bundles'
    elif '/EvaMascot/' in name or '/Features/Eva/' in name: role='EVA character and animation assets'
    elif 'AppIcon' in name: role='Static system icons'
    elif 'HeroWelcome' in name: role='Onboarding film and poster'
    else: role='Decorations, buttons, brand and feedback'
    usage[role]+=1

out.write_text(json.dumps(dict(
    scope="Source inventory. Declarations may be conditional or share a host. Counts do not establish UI test coverage.",
    roots=['home','plan','track','insights','eva'], routes=routes,settings=settings,assetRoles=usage,
    featureDeclarations=collections.Counter(p['kind'] for p in presentations),
    locations=presentations),indent=2)+'\n')
print(len(routes),'routes',len(settings),'settings',len(presentations),'presentation declarations',len(assets),'runtime files')


# Include every app-owned target and production package. Index call sites so
# reviewers can jump to a change, without giving source matches credit for a
# successful presentation, gesture or data round trip. Count multiple calls on
# one line independently. Optional branches and view modifiers can be shared.
families = {
    "presentation": "sheet fullScreenCover popover confirmationDialog alert inspector presentationDetents",
    "navigation": "NavigationStack NavigationSplitView NavigationLink TabView Tab navigationDestination onOpenURL onContinueUserActivity",
    "actions": "Button Menu Link EditButton ShareLink ControlWidgetButton ControlWidgetToggle AppIntent contextMenu swipeActions keyboardShortcut",
    "edit": "TextField SecureField TextEditor Toggle Slider Picker Stepper ColorPicker DatePicker PhotosPicker MultiDatePicker searchable onSubmit submitLabel focused",
    "scroll": "List ScrollView ScrollViewReader Table refreshable onScrollPhaseChange onScrollGeometryChange",
    "gesture": "gesture simultaneousGesture highPriorityGesture onTapGesture onLongPressGesture DragGesture TapGesture SpatialTapGesture MagnifyGesture LongPressGesture onHover onDrag onDrop draggable dropDestination onMove onDelete",
    "accessibility": "accessibilityAction accessibilityActions accessibilityAdjustableAction accessibilityScrollAction accessibilityRotor accessibilityRepresentation",
    "native": "present pushViewController UIHostingController UIAlertController UIActivityViewController addGestureRecognizer addTarget addAction",
    "appearance": "ScenicStage ScenicOrb ScenicGlassRim lifeBoardWidgetGlass AdaptiveAtmosphere FeatureScenicCanvas ScenicBackdrop ScreenScaffold PresentationScaffold glassEffect lifeBoardSystemGlass GlassEffectContainer containerBackground",
}
family = {name:group for group,names in families.items() for name in names.split()}
call = re.compile(r'(?<![\w])('+'|'.join(family)+r')\s*(?=[({])')
types = re.compile(r'\b(?:enum|struct|class)\s+(\w+)(?:<[^{}]*?>)?\s*:\s*(?:[\w.]+,\s*)*(?:SwiftUI\.)?(View|Widget|WidgetBundle|ControlWidget|UIViewController|UIHostingController|UIViewRepresentable|UIViewControllerRepresentable|AppIntent|ViewModifier)\b')
targets = {key:Path(key) for key in ('LifeBoard','LifeBoardShareExtension','LifeBoardWidgets','LifeBoardWatch','LifeBoardWatchWidgets')}
targets.update({p.parent.name:p for p in sorted(Path('Packages').glob('*/Sources'))})
totals = {}
locations = {}
for target,directory in targets.items():
    sites = collections.Counter()
    found = collections.Counter()
    count = 0
    for src in sorted(directory.rglob('*.swift')):
        if '.build' in src.parts:continue
        count += 1
        source=src.read_text()
        # Ignore documentation, comments and ordinary string literals. This
        # is a lexical index. It cannot resolve overloads or runtime branches.
        source=re.sub(r'//[^\n]*|/\*.*?\*/|""".*?"""|"(?:\\.|[^"\\\n])*"',
                      lambda m:' ' + '\n'*m[0].count('\n'),source,flags=re.S)
        items=collections.defaultdict(list)
        for m in types.finditer(source):
            found[m[2]]+=1
            items['types'].append([m[1],m[2],source.count('\n',0,m.start())+1])
        for m in call.finditer(source):
            if re.search(r'\bfunc\s+$', source[max(0,m.start()-16):m.start()]):continue
            items[m[1]].append(source.count('\n',0,m.start())+1)
            sites[family[m[1]]]+=1
        if items:locations[str(src)]=dict(sorted(items.items()))
    totals[target]=dict(files=count,declarations=found,sites=sites)
audit = dict(scope="Lexical Swift index. A match is a review location. It does not establish screen reachability, appearance or test coverage.",
             families=families,targets=totals)
index=out.with_name('interaction-surfaces.json')
with index.open('w') as f:
    f.write(json.dumps(audit,indent=2)[:-2]+',\n  "locations": {\n')
    f.write(',\n'.join('    '+json.dumps(file)+': '+json.dumps(v,separators=(',',':')) for file,v in locations.items()))
    f.write('\n  }\n}\n')
assert json.loads(index.read_text())['locations']==locations
print(sum(t['files'] for t in totals.values()),'files scanned,',len(locations),'with review locations')
