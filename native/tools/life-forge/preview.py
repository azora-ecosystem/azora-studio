"""Stage a standalone example from a freshly saved Studio character."""
import json
from pathlib import Path
import shutil
import sys

source, dest = map(Path, sys.argv[1:])
scene = json.loads((source/'scene.azscene').read_text())
components = [row['components'] for row in scene['entities']]
actor, = [c for c in components if 'LifeRig' in c]
x, y, z = actor['Transform']['translation']
camera = next(c for c in components if 'Camera3d' in c)
camera['Transform'].update(translation=[x,y+1.63,z+.98], rotation=[0,0,0])
camera['Camera3d'].update(fov=18, near=.01)
actor['LifeRig']['clip'] = 0
head, = [c for c in components if 'Portrait' in c]
head['Speech']['onStart'] = True
for c in components:
    # A matte backdrop just behind the actor keeps the portrait free of grid lines.
    if c.get('Name',{}).get('value') == 'Back wall':
        c.pop('FusionMaterial', None)
        c['Name']['value'] = 'Portrait backdrop'
        c['Transform'].update(translation=[x,3,z-3.1], scale=[26,6,.2])
        c['StandardMaterial'].update(color=[.85,.83,.80,1], emission=.49)
    slot = c.get('WardrobePart',{}).get('slot')
    if slot in ('Button','Coat'):
        c['Visibility']['visible'] = True
    if slot in ('Sleeve','Cuff'):
        c['StandardMaterial']['color'] = [.10,.36,.58,1]
scene['entities'].append({'parent':-1,'components':{
    'Name': {'value':'Breeze'},
    'Wind': {'enabled':True,'speed':2.8,'direction':270,'gusts':.68,
             'gustFrequency':.65,'turbulence':.38,'volume':.03}}})
manifest = json.loads((source/'azora.azon').read_text())
manifest['project']['name'] = 'Portrait'
dest.mkdir(exist_ok=False, parents=True)
for path in ('Materials','LifeForge'):
    shutil.copytree(source/path, dest/path)
(dest/'src').mkdir()
shutil.copyfile(Path(__file__).with_name('preview.az'),dest/'src/main.az')
for name, data in [('scene.azscene',scene),('azora.azon',manifest)]:
    (dest/name).write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
