#!/bin/bash
# prelude.cs の関数を使える状態で、起動中の Unity Editor に C# を eval させ、result だけを出す
# usage: ev.sh -e '<C#>'  /  ev.sh <file.cs>
D=$(cd "$(dirname "$0")" && pwd)
ROOT=$(git -C "$D" rev-parse --show-toplevel)
if [ "$1" = "-e" ]; then BODY="$2"; else BODY="$(cat "$1")"; fi
CODE="$(cat "$D/prelude.cs") $BODY"
cd "$ROOT" && unity command eval --no-banner --result-only -- --code "$CODE" --timeout 30000 2>&1 | python3 -c 'import sys,json
s=sys.stdin.read()
try:
  d=json.loads(s); print(d.get("result") if d.get("success") else s)
except Exception: print(s)'
