# removes pbxproj lines for .swift file references whose file no longer exists (app/test/widget sources registered with a path)
import re,os,sys
os.chdir('/Users/saransh1337/Developer/Projects/Tasker/.claude/worktrees/lifeboard-next')
pp='LifeBoard.xcodeproj/project.pbxproj'
s=open(pp).read(); L=s.split('\n')
missing={}
for l in L:
    m=re.search(r'^\t\t([0-9A-F]{24}) /\* (.+?\.swift) \*/ = \{isa = PBXFileReference;.*?path = "?([^";]+)"?;',l)
    if m and '/' in m.group(3) and m.group(3).startswith(('LifeBoard','Shared')) and not os.path.exists(m.group(3)):
        missing[m.group(1)]=m.group(2)
if not missing: print('none missing'); sys.exit()
out=[]
for l in L:
    if any(i in l for i in missing): continue
    if any(('/* %s in Sources */'%n) in l for n in missing.values()): continue
    out.append(l)
print(sorted(missing.values()),len(L)-len(out),'lines removed')
open(pp,'w').write('\n'.join(out))
