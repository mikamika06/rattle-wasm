#!/bin/bash
set -euo pipefail

: "${TOOL:?set TOOL to the rattle-wasm executable}"
release=$(realpath "${1:?usage: TOOL=... scripts/test-verdict.sh RELEASE_DIR}")
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
work=$(realpath "$work")
stem=$work/rounding
cat > "$work/main.rt" <<'RT'
#![total]

fn count(demand: u16) -> u32
    ensures { demand ≤ 3 * result }
    ensures { 3 * result < demand + 3 }
{
    (demand as u32 + 2) / 3
}

fn main() -> u8
    ensures { result ≡ 3 }
{
    count(8) as u8
}
RT
echo 'pub from Rattle.core.specs.Lemmas.Auto use auto as default_tactic' > "$work/Lib.antt"

for step in bodies theorem verdict; do
    args=()
    while IFS= read -r word; do
        if [ "$word" = @EXTRA@ ]; then
            args+=(--antt "Lib.antt=$work/Lib.antt")
            continue
        fi
        word=${word//@NAME@/rounding}
        word=${word//@OUT@/$stem}
        word=${word//@ROOT@/$work/main.rt}
        args+=("$word")
    done < "$release/toolchain/steps/$step.args"
    if [ "$step" = verdict ]; then
        args+=(--mir)
    fi
    (cd "$release/toolchain/root" && "$release/bin/rattle" "${args[@]}")
done

"$TOOL" --verdict-mir "$stem.verdict" --show rounding::count --output "$stem.wasm" 2> "$work/report" ||
    { cat "$work/report" >&2; exit 1; }
grep -q 'rounding::count' "$work/report"
grep -q 'statements compiled to traps: 0' "$work/report"
status=0
node "$here/host/node.mjs" "$stem.wasm" || status=$?
[ "$status" = 3 ]

reject() {
    local expected=$1 status=0
    shift
    "$TOOL" --output "$work/rejected.wasm" "$@" 2> "$work/error" || status=$?
    [ "$status" = 1 ]
    grep -Fq "$expected" "$work/error"
    [ ! -e "$work/rejected.wasm" ]
}

head -c 100 "$stem.verdict" > "$work/short"
reject damaged --verdict-mir "$work/short"
reject "can't read" --verdict-mir "$work/missing"
reject usage --verdict-mir "$stem.verdict" --crate-name other
reject usage --verdict-mir "$stem.verdict" "$stem.verdict"
reject usage --verdict-mir "$stem.verdict" --verdict-mir "$stem.verdict"
reject usage --verdict-mir
echo 'verdict MIR: passed'
