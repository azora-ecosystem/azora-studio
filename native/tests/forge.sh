#!/usr/bin/env bash
# Exercises both panels, save, grouped undo/redo and the assistant's actual
# process + proposal path in an isolated starter. No model connection.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-forge.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
export AZORA_CODEX_BIN="$ROOT/tests/assistant-fixture.py"
export AZORA_STUDIO_PROJECT="$scratch/Demo" AZORA_SHADER_DIR="$BUILD/shaders"
export AZORA_STUDIO_SCRIPT="\
wait 14; command fieldCycle Camera3d.projection; command showLife; command addSam;\
command editRig face; command editRig play; wait 15; command editRig stop; command editRig body;\
wait 6; command createLife; wait 4; command editRig effector; command editRig ikY;\
command editUndo; command editRedo; command editRig copyPose; command editRig face;\
command editRig shift; command editRig pastePose; command editUndo; command editRedo;\
command editRig shift; command editRig play; wait 14; command editRig stop;\
command editRig wind; wait 9; command editRig body; command editRig walk; wait 12;\
command editRig run; wait 14; command editRig stop; command editRig wind;\
command showVehicles; command showAssistant invalid test scene; command askAssistant;\
wait 95; command applyAssistant; command showAssistant test scene; command askAssistant;\
wait 95; command applyAssistant; command editUndo; command editRedo; command fileSave; wait 8; quit"
"$BUILD/azora-studio"
python3 - "$scratch/Demo/scene.azscene" <<'PY'
import json,sys
scene = json.load(open(sys.argv[1]))['entities']
names = [e['components']['Name']['value'] for e in scene]
assert scene[0]['components']['Camera3d']['projection'] == 'Orthographic'
assert names.count('Sam') == 1 and scene[names.index('Sam')]['components']['LifeSkin']['count'] == 180
assert scene[names.index('Smile L')]['components']['SkinMorph']['enabled']
assert scene[names.index('Sam • Head')]['components']['SkinJoint']['index'] == 51
assert scene[names.index('Wrist R')]['parent'] == names.index('Elbow R')
assert names.count('Human') == 1 and names.count('Car') == 1 and names.count('sphere') == 1, names
assert scene[names.index('Car')]['components']['VehiclePilot']['kind'] == 'Car'
assert scene[names.index('sphere')]['components']['Mesh3d']['shape'] == 'Sphere'
assert scene[names.index('Shirt')]['parent'] == names.index('Spine')
assert scene[names.index('Sleeve')]['parent'] == names.index('Arm 2 L')
assert scene[names.index('Car')]['components']['VehicleSetup']['wheels'] == 6
assert scene[names.index('Head')]['parent'] == names.index('Spine')
head = scene[names.index('Head')]['components']
assert head['Speech']['voice'] == 'AmericanFemale' and not head['Speech']['onStart']
assert head['SecondaryMotion']['part'] == 'Hair'
assert scene[names.index('Shirt')]['components']['SecondaryMotion']['part'] == 'Cloth'
assert scene[names.index('Human')]['components']['LifeRig']['clip'] == 2
assert all(not {'Speaker','SpeechPose','HairPose','FlexState','InstanceGeometry'} & e['components'].keys() for e in scene)
assert sum('FaceTrack' in e['components'] for e in scene) == 9
def poses(name):
    rows = scene[names.index(name)]['components']['RigTrack']['keys'].split(';')
    return {int(row.split(',')[1]): [float(n) for n in row.split(',')[2:]]
            for row in rows if row.startswith('0,')}
assert scene[names.index('Ankle')]['components']['LimbIK']['pole'] == [0,0,1]
assert poses('Leg 1 L')[0][3] < 0 and poses('Knee')[0][3] > 0
assert poses('Knee')[0] == poses('Knee')[1]
assert poses('Leg 1 L')[0] == poses('Leg 1 L')[1]
assert set(poses('Head')) == {2,39,90}
assert scene[names.index('Spine')]['parent'] == names.index('Human')
assert scene[names.index('Wheel 6')]['parent'] == names.index('Car')
print('Studio assembly and chat checks passed')
PY
