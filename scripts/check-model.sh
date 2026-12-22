#!/usr/bin/env bash
set -euo pipefail

rattle=${RATTLE_SRC:?set RATTLE_SRC to a checkout of https://github.com/anthropics/rattle}
antt=${ANTT:-antt}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

libraries="\"std\": \"$rattle/rattle/antt/lib\", \"native\": \"$rattle/rattle/antt/lib/native\", \"RattleGenerated\": \"$rattle/rattle/logic/generated\""
extensions='"native-extensions": ["nat", "char", "string"]'

project() {
  mkdir -p "$work/$1/src"
  echo "{\"name\": \"$1\", \"mounts\": {$libraries$2}, $extensions}" > "$work/$1/antt-project.json"
}

project types ''
project specs ', "Rattle.escrow.types": "../types"'
project model ', "Rattle.escrow.types": "../types", "Rattle.escrow.specs": "../specs"'
cp "$root/model/types/src/Lib.antt" "$work/types/src/"
cp "$root/escrow/specs/Lib.antt" "$work/specs/src/"
cp "$root/escrow/proofs/Safety.antt" "$root/model/src/"*.antt "$work/model/src/"

if [ $# -gt 0 ]; then
  awk '
    BEGIN {
      print "from model.Conformance use Row, accepted, ledger, predicted, rejected, request, row"
      print "from Rattle.escrow.types use"
      print "    AccountMismatch, BalanceOverflow, Cancel, Cancelled, Completed, Deposit, Dispute, Disputed, Funded,"
      print "    Initialized, InsufficientFunds, InvalidAmount, InvalidTransition, MissingSignature, Release,"
      print "    UnauthorizedSigner"
      print "from std.Bool use false, true"
      print "from std.List use List, [], map, ◌∷◌"
      print "from std.Path use refl, ◌≡◌"
    }
    function close_group() { print "  []\n"; print "pub agrees" n " : map predicted rows" n " ≡ rows" n; print "agrees" n " = refl" }
    (NR - 1) % 90 == 0 { if (n) close_group(); n++; print "\nabbrev rows" n " : List Row\nrows" n " =" }
    { print }
    END { close_group() }
  ' "$1" > "$work/model/src/Table.antt"
  echo 'pub mod Table' >> "$work/model/src/Lib.antt"
  echo "$(wc -l < "$1") recorded executions to compare with the specification"
fi

cd "$work/model"
"$antt" check --no-cache src
