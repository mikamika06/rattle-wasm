set -euo pipefail

: "${TREE:?set TREE to the upstream source tree}"
: "${STAGE:?set STAGE to a stage directory of a finished bootstrap}"
RATTLE=${RATTLE:-$STAGE/rattle}
LIBRARY=core,os,access,heap,global,alloc,std
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

crate_name() {
  echo "${1##*[/:]}"
}

crate_root() {
  { ls "$TREE/${1%:*}"/src/{lib,main}.rt "$TREE/build/${1%:*}/src/lib.rt" "$TREE/${1%:*}"/src/{lib,main}.rs 2> /dev/null || true; } | head -n 1
}

crate_dependencies() {
  [ "$1" = library/core ] || echo library/core
  local build="$TREE/${1%:*}/BUILD.bazel"
  awk '
    { sub(/#.*/, "") }
    NR == FNR {
      if ($1 == "deps" && $2 == "=") {
        sub(/,$/, "", $3)
        lists[$3] = 1
      }
      next
    }
    ($1 == "deps" || $1 in lists) && $2 == "=" && $3 ~ /^\[/ { open = 1 }
    open {
      if (sub(/\].*/, "")) open = 0
      count = split($0, fields, "\"")
      for (field = 2; field < count; field += 2)
        if (index(fields[field], "//") == 1) print substr(fields[field], 3)
    }' "$build" "$build"
}

crate_closure() (
  declare -A seen
  visit() {
    local dependency
    seen[$1]=yes
    for dependency in $(crate_dependencies "$1"); do
      [ "${seen[$dependency]:-}" ] || visit "$dependency"
    done
    echo "$1"
  }
  for crate; do
    [ "${seen[$crate]:-}" ] || visit "$crate"
  done
)
