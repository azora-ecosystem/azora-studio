#!/usr/bin/env python3
"""Offline stand-in for codex exec. No API credentials or network needed."""
import json
from pathlib import Path
import sys

args = sys.argv[1:]
assert args[0] == "exec" and args[-1] == "-"
assert args[args.index("-m")+1] == "gpt-6.3-astra"
assert args[args.index("--sandbox")+1] == "read-only"
assert 'model_reasoning_effort="medium"' in args
schema = json.loads(Path(args[args.index("--output-schema")+1]).read_text())
assert "actions" in schema["required"]
prompt = sys.stdin.read()
assert "test scene" in prompt
action = dict(kind="car", count=6, position=[3,0,0], size=[1,1,1], color=[0,0,1])
second = dict(action, kind="sphere", count=0, position=[0,2,0])
if prompt.rstrip().endswith("invalid test scene"):
    second["kind"] = "quit"
Path(args[args.index("-o")+1]).write_text(json.dumps(dict(reply="Preview", actions=[action,second])))
