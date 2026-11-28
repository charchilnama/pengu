#!/bin/bash
# Creates the Ed25519 update-signing key pair (once) and prints ONLY the public key.
# The private key lives at ~/.pengu-release/ed25519.key (dir 0700, file 0600), never in the repo,
# never printed or logged. If it already exists it is NOT overwritten (the public key is re-derived).
set -euo pipefail
cd "$(dirname "$0")/.."
KEYDIR="$HOME/.pengu-release"
KEY="$KEYDIR/ed25519.key"
BIN="${TMPDIR:-/tmp}/pengu-releasesign"
mkdir -p "$KEYDIR"; chmod 700 "$KEYDIR"
swiftc -O -swift-version 6 -o "$BIN" tools/releasesign/main.swift Sources/Pengu/Update/UpdateLogic.swift
"$BIN" keygen "$KEY"
