#!/usr/bin/env bash
# =====================================================================
# make-csr.sh — run ON THE DEVICE that will use the certificate
# (lab-server, a branch PC, or a pathologist's workstation).
#
# The private key is created here and NEVER leaves this machine.
# Only the .csr file is sent to the IT officer with the request form.
#
# Usage:
#   ./make-csr.sh portal.pulsepoint.test                 # server key (unencrypted, nginx reads it)
#   ./make-csr.sh branch-mirpur-pc01.pulsepoint.test     # branch client key
#   ./make-csr.sh dr.farhana.rahman@pulsepoint.test --encrypt   # signing key, passphrase-protected
# Output: ./<name>.key (mode 600) and ./<name>.csr
# =====================================================================
set -euo pipefail
umask 077

NAME="${1:-}"; MODE="${2:-}"
[[ "$NAME" =~ ^[a-z0-9.@-]+$ ]] || { echo "Usage: $0 <name> [--encrypt]"; exit 1; }
BASE="${NAME//@/_at_}"
[[ -s "$BASE.key" ]] && { echo "$BASE.key already exists — refusing to overwrite"; exit 1; }

enc=()
[[ "$MODE" == "--encrypt" ]] && enc=(-aes-256-cbc)
if [[ -n "${DEVICE_KEY_PASS:-}" && "$MODE" == "--encrypt" ]]; then enc+=(-pass env:DEVICE_KEY_PASS); fi

if ! openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 "${enc[@]}" -out "$BASE.key"; then
  rm -f "$BASE.key"
  echo "Key NOT created: the passphrase must be at least 4 characters and typed the same twice. Run again."; exit 1
fi
pass_in=()
if [[ -n "${DEVICE_KEY_PASS:-}" && "$MODE" == "--encrypt" ]]; then pass_in=(-passin env:DEVICE_KEY_PASS); fi
openssl req -new -key "$BASE.key" "${pass_in[@]}" -subj "/CN=$NAME" -out "$BASE.csr"
chmod 600 "$BASE.key"; chmod 644 "$BASE.csr"

echo "Created $BASE.key (keep it here) and $BASE.csr (send this with the request form)."
echo "CSR SHA-256: $(openssl req -in "$BASE.csr" -outform DER | sha256sum | cut -d' ' -f1)"
