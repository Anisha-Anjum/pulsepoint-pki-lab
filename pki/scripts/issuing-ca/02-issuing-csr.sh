#!/usr/bin/env bash
# STEP 2 — run ONCE on the issuing-ca VM.
# Creates the issuing CA key (ECDSA P-384, encrypted) and its CSR.
# Only the CSR (public) is carried to the root-ca VM; the key never leaves.
#
# Usage:  sudo PKI_HOME=/opt/pulsepoint ./02-issuing-csr.sh
source "$(dirname "$0")/../common.sh"

I="$PKI_HOME/issuing-ca"
[[ -s "$I/private/issuing-ca.key" ]] && die "Issuing key already exists — refusing to overwrite."

init_ca_dir "$I"
mkdir -p "$LOG_DIR"

info "Generating issuing CA private key (ECDSA P-384, AES-256 encrypted)."
# shellcheck disable=SC2046
if ! openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 \
  -aes-256-cbc $(passout_issuing) -out "$I/private/issuing-ca.key"; then
  rm -f "$I/private/issuing-ca.key"    # OpenSSL leaves an empty file behind
  die "Issuing key NOT created: the passphrase must be at least 4 characters and typed the same twice. Run this script again."
fi
chmod 400 "$I/private/issuing-ca.key"

# shellcheck disable=SC2046
openssl req -config "$ISSUING_CNF" -new -key "$I/private/issuing-ca.key" $(passin_issuing) \
  -out "$I/csr/issuing-ca.csr"

ok "CSR created: $I/csr/issuing-ca.csr"
echo "CSR SHA-256: $(openssl req -in "$I/csr/issuing-ca.csr" -outform DER | sha256sum | cut -d' ' -f1)"
warn "Read this hash aloud to the root operator during the ceremony so they can confirm the CSR was not swapped."
