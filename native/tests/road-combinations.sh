#!/usr/bin/env bash
# The public commands drive the same sketch and the same type editor as the controls.
set -euo pipefail
source "$(dirname "$0")/road-studio.sh"
studio mix "$panel command roadRecipe open; command roadRecipe Cycle; command roadRecipe Tram; command roadRecipe Trackside; command roadRecipe CentreT; wait 6;
    command roadRecipe Create; wait 10; command sectionSelect 4; command sectionDuplicate; wait 3;
    command editUndo; wait 4; command roadDraw -140 0 140 0; wait 30; command roadRecipe Railway;
    wait 10; command sectionSelect 0; command sectionChoose gates Automatic; wait 6; command roadDraw 0 -130 0 130; wait 30; command roadRegion RO; wait 10;
    command roadRegion US; wait 10; command editUndo; wait 20;"
studio layouts "$panel command roadPick street; command roadLayout Y 240 230 310 230; wait 30;
    command roadLayout X -220 210 -140 210; wait 20; command editUndo; wait 20;"
studio arms "$panel command roadRecipe open; command roadRecipe Trolleybus; command roadRecipe Joined;
    command roadRecipe Create; wait 6; command sectionSelect 2; command sectionChoose arms Split; wait 10;
    command roadDraw -140 -95 -40 -95; wait 20;"
python3 - "$project" "$scratch" <<'PY'
import json, pathlib, sys
project, scratch = map(pathlib.Path, sys.argv[1:])
def streets(step):
    parts = [e['components'] for e in json.loads((scratch / (step + '.azscene')).read_text())['entities']]
    assert any(p.get('RoadGroup', {}).get('markings') == 'RO' for p in parts), step
    return [p['RoadSegment'] for p in parts if 'RoadSegment' in p]
mix = streets('mix')
assert len(mix) == 4, mix
assert sum(any(a['use'] == 'Railway' and a.get('gates') == 'Automatic' for a in json.loads((project / s['type']).read_text())['strips']) for s in mix) == 2
strips = json.loads((project / 'Roads/city-street.azon').read_text())['strips']
tram = [s for s in strips if s['use'] == 'Tram']
assert [s['poles'] for s in tram] == ['CentreT', 'CentreT'] and 'line' not in tram[0], tram
assert [s['use'] for s in strips].count('Bike') == 2
assert len(streets('layouts')) == 7
trolley = [json.loads(p.read_text())['strips'] for p in (project / 'Roads').glob('city-street*.azon')]
assert any([s['arms'] for s in row if s['use'] == 'Trolleybus'] == ['Split', 'Split'] for row in trolley), trolley
assert len(streets('arms')) == 8
print('Street design, railway crossing, region, undo and layout persistence passed')
PY
