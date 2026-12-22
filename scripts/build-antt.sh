#!/usr/bin/env bash
set -euo pipefail

cd "$1/antt"
rustup target add x86_64-unknown-linux-musl
cd "$1/rattle"
source bootstrap/steps.sh
build_antt --config profile.release.lto=false --config profile.release.codegen-units=16
