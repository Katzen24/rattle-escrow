#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
source=$(realpath "${RATTLE_SRC:?set RATTLE_SRC to a checkout of https://github.com/anthropics/rattle that was bootstrapped}")/rattle
rattle=$(realpath "${RATTLE:-$source/build/rattle}")
threads=${JOBS:-4}
work=${WORK:-$(mktemp -d)}
export LC_ALL=C GLIBC_TUNABLES=glibc.malloc.top_pad=67108864:glibc.malloc.hugetlb=1:glibc.malloc.tcache_count=1000
mkdir -p "$work"
work=$(realpath "$work")

declare -A below=(
  [core]="" [os]="core" [access]="core os" [global]="core" [alloc]="core global" [heap]="core access os"
  [std]="core os access global alloc heap"
)
declare -A depth=([core]=2 [os]=1 [access]=0 [alloc]=6 [heap]=4 [std]=9)
library="core os access global alloc heap std"
allowed=${library// /,}

each() {
  local option=$1 extension=$2 name
  for name in ${@:3}; do echo "$option $work/$name.$extension"; done
}

run() {
  local step=$1 name=$2 output=$3 made
  [ -e "$work/$output" ] && return
  echo "$step $name"
  "$rattle" "$step" --crate-name "$name" --output "$work/$output.new" "${@:4}"
  for made in "$work/$output.new"*; do mv "$made" "${made/$output.new/$output}"; done
}

logic_library() {
  local name=$1 folder=$2
  bash "$source/bazel/hash_library.sh" "$name" "$folder" $(find -L "$folder" -name '*.antt' -printf '%P\n' | sort) >> "$work/hashes"
  echo "--logic $name=$folder" >> "$work/logic.options"
}

: > "$work/hashes"
: > "$work/logic.options"
sed -En '/^    name = "(compiler_logic|stated_logic|logic)"/,/^\)/ s|.*"//(.*)": "(.*)",|\1 \2|p' "$source/bazel/BUILD.bazel" |
  sed 's|^antt:std|antt/lib|; s|^antt:native|antt/lib/native|; s|^antt:text|antt/lib/native-text|; s|^antt:reals|antt/lib/reals|
    s|^antt:|antt/port/|; s|^logic/linux/table|build/call-table|' > "$work/libraries"
while read -r folder name; do logic_library "$name" "$source/$folder/src"; done < "$work/libraries"
logic="--logic-hashes $work/hashes $(tr '\n' ' ' < "$work/logic.options") --threads $threads"
run logic logic logic $logic
logic+=" --checked-logic $work/logic"

done_so_far=
for name in $library; do
  folder=$source/library/$name file=$source/library/$name/src/lib.rt
  interfaces=$(each --interface rti ${below[$name]})
  layouts=$(each --codegen-interface rtc ${below[$name]})
  specs=$(cd "$folder"; for part in specs lemmas proofs/Impls.antt proofs/Impls; do
    [ ! -e "$part" ] || find "$part" -name '*.antt'; done | sort -u |
    sed "s|^specs/\(.*\)|--antt \1=$folder/&|; s|^lemmas/\(.*\)|--antt Lemmas/\1=$folder/&|; s|^proofs/.*|--antt ../&=$folder/&|")
  proofs=$(cd "$folder"; [ ! -d proofs ] || find proofs -name '*.antt' | sort | sed "s|^proofs/\(.*\)|--antt \1=$folder/&|")
  unproved=$(sed -n '/ unproved = \[/,/\]/s/.*"\(.*\)".*/--unproved-module \1/p' "$folder/BUILD.bazel")
  limit=${depth[$name]:+--max-type-depth ${depth[$name]}}
  earlier=$(each --contracts contracts $done_so_far)

  run interface "$name" "$name.rti" --library-crates "$allowed" --codegen-output "$work/$name.rtc" $interfaces $layouts "$file"
  run contracts "$name" "$name.contracts" --library-crates "$(echo $done_so_far $name | tr ' ' ,)" $logic \
    $limit $interfaces $layouts $earlier $specs --untracked "$file"
  run theorem "$name" "$name.theorem" --library-crates "$name" $logic $limit $interfaces $layouts $earlier \
    --contracts "$work/$name.contracts" $unproved $proofs --sliced --untracked "$file"
  done_so_far+=" $name"
done

base=$(each --contracts contracts $library)
prove() {
  local name=$1 file=$root/$1/src/lib.rt specs proofs interfaces contracts
  specs=$(cd "$root/$name"; [ ! -d specs ] || for spec in specs/*.antt; do echo "--antt ${spec#*/}=$PWD/$spec"; done)
  proofs=$(cd "$root/$name"; [ ! -d proofs ] || for proof in proofs/*.antt; do echo "--antt ${proof#*/}=$PWD/$proof"; done)
  interfaces=$(each --interface rti core std "${@:2}")
  contracts="$base $(each --contracts contracts "${@:2}")"
  run interface "$name" "$name.rti" --codegen-output "$work/$name.rtc" $interfaces $(each --codegen-interface rtc core std "${@:2}") "$file"
  run contracts "$name" "$name.contracts" $logic --untracked $interfaces $contracts $specs "$file"
  run theorem "$name" "$name.theorem" $logic --untracked $interfaces $contracts --contracts "$work/$name.contracts" $proofs "$file"
  run typing "$name" "$name.typing" $logic $contracts --contracts "$work/$name.contracts" "$work/$name.theorem"
}

programs="walkthrough selftest conformance"
for name in escrow $programs app linux rattle-escrow; do rm -rf "$work/$name".* "$work/$name"; done
prove escrow
for name in $programs; do prove "$name" escrow; done
run theorem app app.theorem $logic --untracked $(each --interface rti core std $programs) $base $(each --contracts contracts $programs) \
  "$root/app/src/main.rt"

cp -R "$work/logic" "$work/linux"
logic_library RattleLinuxHost "$source/logic/linux/host/src"
logic="--logic-hashes $work/hashes $(tr '\n' ' ' < "$work/logic.options") --threads $threads"
"$rattle" logic --crate-name linux --output "$work/linux" $logic
run verdict app rattle-escrow $logic --checked-logic "$work/linux" \
  $(for name in $library; do echo "$work/$name.theorem"; done) \
  $(for name in escrow $programs; do echo "$work/$name.typing"; done) "$work/app.theorem"

install -D "$work/rattle-escrow" "$root/dist/rattle-escrow"
cd "$root/dist" && sha256sum rattle-escrow | tee SHA256SUMS
