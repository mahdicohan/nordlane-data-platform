#!/bin/sh
# Invokes the export Lambda until it reports that all tables are done. Each call stops
# before the Lambda time limit and the next one continues from the saved positions.
# Runs inside the LocalStack container (task lake:export). Expects LAKE_BUCKET.
set -eu

aws="sh /opt/nordlane/scripts/aws.sh"

echo '{}' > /tmp/export-payload.json
call=1
while :; do
    started=$(date +%s)
    $aws lambda invoke --function-name nordlane-export --cli-read-timeout 0 \
        --payload fileb:///tmp/export-payload.json /tmp/export-result.json \
        > /tmp/export-invoke.json
    seconds=$(( $(date +%s) - started ))
    done=$(python3 - "$call" "$seconds" <<'PY'
import json, sys
call, seconds = sys.argv[1], sys.argv[2]
invoke = json.load(open("/tmp/export-invoke.json"))
result = json.load(open("/tmp/export-result.json"))
if "FunctionError" in invoke:
    print(f"call {call}: export failed: {json.dumps(result)}", file=sys.stderr)
    sys.exit(1)
rows = {}
for batch in result["batches"]:
    rows[batch["table"]] = rows.get(batch["table"], 0) + batch["rows"]
moved = ", ".join(f"{t} {n:,}" for t, n in rows.items() if n) or "no new rows"
print(f"call {call} ({seconds} s): {moved}", file=sys.stderr)
print("yes" if result["done"] else "no")
PY
)
    [ "$done" = yes ] && break
    call=$((call + 1))
done

$aws s3 ls "s3://$LAKE_BUCKET/raw/" --recursive --summarize --human-readable | tail -n 2
