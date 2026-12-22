#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
source=${RATTLE_SRC:?set RATTLE_SRC to a checkout of https://github.com/anthropics/rattle}/rattle
work=${WORK:-$(mktemp -d)}
mkdir -p "$work"
state=$(cd "$root" && find escrow walkthrough selftest conformance app -name '*.rt' -print0 | sort -z | xargs -0 cat | sha256sum | cut -c1-12)
export WORK=$work/$state PATH=$source/build/cargo/release:$PATH

cat > "$work/crates" <<END
core $source/library/core/src/lib.rt
os $source/library/os/src/lib.rt core
access $source/library/access/src/lib.rt core os
global $source/library/global/src/lib.rt core
alloc $source/library/alloc/src/lib.rt core global
heap $source/library/heap/src/lib.rt core access os
std $source/library/std/src/lib.rt core access alloc global heap os
escrow $root/escrow/src/lib.rt core std
walkthrough $root/walkthrough/src/lib.rt core std escrow
selftest $root/selftest/src/lib.rt core std escrow
conformance $root/conformance/src/lib.rt core std escrow
app $root/app/src/main.rt core std walkthrough selftest conformance
END

"$source/reference/stage0/stage0.sh" --unproved "$work/crates" "$work/rattle-escrow"
install -D "$work/rattle-escrow" "$root/dist/rattle-escrow-unproved"

cd "$root/dist"
cmp <(./rattle-escrow conformance) <(./rattle-escrow-unproved conformance)
echo "dist/rattle-escrow-unproved gives the same 1,350 executions as dist/rattle-escrow"
