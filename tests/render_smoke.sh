#!/bin/bash
set -u

usage() {
	echo "usage: tests/render_smoke.sh [--out DIR] [--style NAME] [--only SUBSTRING]   (GODOT=<path> to pick the binary, MVFX_TIMEOUT=<seconds> per render)"
}

OUT=""
STYLE=""
ONLY=""
while [ $# -gt 0 ]; do
	case "$1" in
		-h|--help) usage; exit 0 ;;
		--out) OUT="$2"; shift 2 ;;
		--style) STYLE="$2"; shift 2 ;;
		--only) ONLY="$2"; shift 2 ;;
		*) usage; exit 2 ;;
	esac
done

PRODUCT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ ! -x "$GODOT" ]; then
	GODOT="$(command -v godot || true)"
fi
if [ -z "$GODOT" ] || [ ! -x "$GODOT" ]; then
	echo "Godot not found: set GODOT=<path to the Godot binary>"
	exit 2
fi
if ! command -v python3 >/dev/null; then
	echo "python3 is needed to read the render report"
	exit 2
fi
if [ -z "$OUT" ]; then
	OUT="$(mktemp -d "${TMPDIR:-/tmp}/mvfx-smoke.XXXXXX")" || exit 2
fi
mkdir -p "$OUT"

specs=()
while IFS= read -r f; do
	if [ -n "$ONLY" ] && [[ "$f" != *"$ONLY"* ]]; then
		continue
	fi
	specs+=("${f#"$PRODUCT"/}")
done < <(find "$PRODUCT/tests/fixtures" "$PRODUCT/addons/maneki_vfx/examples" -name '*.vfx.json' -type f -not -path '*/fixtures/lint/*' | sort)
if [ ${#specs[@]} -eq 0 ]; then
	echo "no specs found"
	exit 2
fi

run_render() {
	local runlog=$1
	shift
	"$@" >"$runlog" 2>&1 &
	local pid=$!
	local limit=$((${MVFX_TIMEOUT:-120} * 5))
	local ticks=0
	while kill -0 "$pid" 2>/dev/null; do
		if [ "$ticks" -ge "$limit" ]; then
			kill "$pid" 2>/dev/null
			sleep 1
			kill -9 "$pid" 2>/dev/null
			wait "$pid" 2>/dev/null
			code=124
			return
		fi
		sleep 0.2
		ticks=$((ticks + 1))
	done
	wait "$pid"
	code=$?
}

failed=0
for rel in "${specs[@]}"; do
	name="${rel#addons/maneki_vfx/}"
	name="${name%.vfx.json}"
	name="${name//\//-}"
	sheet="$OUT/$name${STYLE:+.$STYLE}.sheet.png"
	log="$OUT/$name${STYLE:+.$STYLE}.log"
	rm -f "$sheet"
	args=(--path "$PRODUCT" res://addons/maneki_vfx/tools/render.tscn -- --spec "res://$rel" --out "$sheet")
	if [ -n "$STYLE" ]; then
		args+=(--style "$STYLE")
	fi
	run_render "$log" "$GODOT" "${args[@]}"
	problems=()
	if [ $code -eq 124 ]; then
		problems+=("stopped after ${MVFX_TIMEOUT:-120} s")
	elif [ $code -ne 0 ]; then
		problems+=("exit code $code")
	fi
	errors="$(grep -E '^(ERROR|SCRIPT ERROR|SHADER ERROR):' "$log" | grep -v -E 'leaked at exit|still in use at exit|RID allocations|were never freed' | head -3)"
	[ -z "$errors" ] || problems+=("$(echo "$errors" | head -1 | cut -c1-200)")
	report="$(grep '^MVFX_REPORT ' "$log" | tail -1 | sed 's/^MVFX_REPORT //')"
	summary=""
	if [ -z "$report" ]; then
		problems+=("no MVFX_REPORT line")
	else
		read -r rep_ok cov_max < <(printf '%s' "$report" | python3 -c 'import json,sys
r=json.load(sys.stdin)
cov=r.get("coverage") or [0]
print("true" if r.get("ok") else "false", max(cov))')
		[ "$rep_ok" = "true" ] || problems+=("report ok is false")
		if python3 -c "import sys; sys.exit(0 if float('$cov_max') > 0 else 1)"; then
			summary="coverage max $cov_max"
		else
			problems+=("coverage is 0 in every frame")
		fi
	fi
	if [ ! -f "$sheet" ]; then
		problems+=("no sheet written")
	else
		bytes=$(wc -c <"$sheet" | tr -d ' ')
		[ "$bytes" -ge 20480 ] || problems+=("sheet is only $bytes bytes")
		summary="$((bytes / 1024)) KB, $summary"
	fi
	if [ ${#problems[@]} -eq 0 ]; then
		echo "ok   $rel  ($summary)"
	else
		failed=$((failed + 1))
		joined="$(printf '%s; ' "${problems[@]}")"
		echo "FAIL $rel: ${joined%; }  (log: $log)"
	fi
done

echo ""
echo "$((${#specs[@]} - failed)) of ${#specs[@]} rendered cleanly; sheets and logs in $OUT"
[ $failed -eq 0 ]
