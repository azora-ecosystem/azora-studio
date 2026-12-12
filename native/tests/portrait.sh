#!/usr/bin/env bash
# macOS integration test. Plays an English engine voice at system volume.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/toolchain-env.sh"
BUILD="${AZORA_STUDIO_BUILD_DIR:-$ROOT/build/studio}"
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/azora-portrait.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cp -R "$ROOT/resources/project-browser/templates/3d-empty" "$scratch/Demo"
mkdir "$scratch/shots"
export AZORA_AUDIO_CAPTURE="$scratch/voice.wav"
export AZORA_STUDIO_TRACE=1 AZORA_STUDIO_PROJECT="$scratch/Demo"
export AZORA_SHADER_DIR="$BUILD/shaders" AZORA_STUDIO_SHOTS="$scratch/shots"
export AZORA_STUDIO_SCRIPT="\
wait 18; command showLife; command createLife; wait 6; command editRig face; wait 12;\
command editRig glance; wait 9; shot Portrait; wait 7; command editRig speak; wait 37;\
shot Dialogue; wait 550; command editRig wind; wait 81; shot Wind; wait 12;\
command editRig body; command editRig walk; wait 52; shot Walk; wait 8;\
command editRig run; wait 49; shot Run; wait 6; command editRig stop;\
command editRig wind; command editRig clip; command editRig stop; command fileSave; wait 12; quit"
"$BUILD/azora-studio" > "$scratch/trace" 2>&1 || { tail -30 "$scratch/trace"; exit 1; }
python3 - "$scratch" <<'PY'
import json, re, sys, struct, wave
from pathlib import Path
root = Path(sys.argv[1])
trace = (root/'trace').read_text()
playing = re.findall(r'speech phase=2 time=([\d.E+-]+) jaw=([\d.E+-]+)',trace)
assert len(playing) > 2 and max(float(t) for t,_ in playing) > 1, trace[-1800:]
assert max(float(v) for _,v in playing) > .05 and min(float(v) for _,v in playing) < .05
assert 'speech phase=3 time=0.0 jaw=0.0' in trace and 'speech phase=4' not in trace
for shot in ('Portrait','Dialogue','Wind','Walk','Run'):
    assert (root/'shots'/f'{shot}.png').stat().st_size > 10000
scene = json.loads((root/'Demo/scene.azscene').read_text())
components = [entity['components'] for entity in scene['entities']]
assert all(not {'Wind','Speaker','HairPose','FlexState','SpeechPose','InstanceGeometry'} & c.keys() for c in components)
assert next(c for c in components if 'LifeRig' in c)['LifeRig']['clip'] == 0
speech = next(c for c in components if 'Speech' in c)['Speech']
assert speech['voice'] == 'AmericanFemale' and speech['text'].startswith("Hi, it's")
assert speech['pitch'] == 1 and speech['volume'] == 1 and speech['wordsPerMinute'] == 166
with wave.open(str(root/'voice.wav')) as audio:
    assert audio.getnchannels() == 2 and audio.getframerate() == 48000
    values = list(struct.iter_unpack('<hh', audio.readframes(audio.getnframes())))
    assert len(values) > 96000 and max(abs(left) for left, _ in values) > 1000
    assert sum(abs(right) > 100 for _, right in values) > 10000
print(f'Playback and articulation verified in {len(playing)} samples. Preview state stayed out of the scene.')
PY
if [[ -n "${PORTRAIT_OUTPUT:-}" ]]; then
    python3 "$ROOT/tools/life-forge/preview.py" "$scratch/Demo" "$PORTRAIT_OUTPUT"
    cp -R "$scratch/shots" "$PORTRAIT_OUTPUT.preview"
    cp "$scratch/voice.wav" "$PORTRAIT_OUTPUT.preview/English.wav"
fi
