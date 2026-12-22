#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
table=$(mktemp)
trap 'rm -f "$table"' EXIT

(cd dist && sha256sum --check SHA256SUMS)
dist/rattle-escrow test
dist/rattle-escrow conformance > "$table"
bash scripts/check-model.sh "$table"
