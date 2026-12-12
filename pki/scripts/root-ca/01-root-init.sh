#!/usr/bin/env bash
# STEP 1 — run ONCE on the root-ca VM (network disconnected).
# Creates the encrypted root key (ECDSA P-384), the 10-year self-signed root
# certificate and the first (empty) root CRL.
#
# Usage:  sudo PKI_HOME=/opt/pulsepoint ./01-root-init.sh
source "$(dirname "$0")/../common.sh"

R="$PKI_HOME/root-ca"
[[ -s "$R/private/root-ca.key" ]] && die "Root key already exists at $R/private — refusing to overwrite."

init_ca_dir "$R"
info "Generating root private key (ECDSA P-384, AES-256 encrypted). You will be asked for a passphrase."
# shellcheck disable=SC2046
if ! openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-384 \
  -aes-256-cbc $(passout_root) -out "$R/private/root-ca.key"; then
  rm -f "$R/private/root-ca.key"    # OpenSSL leaves an empty file behind
  die "Root key NOT created: the passphrase must be at least 4 characters and typed the same twice. Run this script again."
fi
chmod 400 "$R/private/root-ca.key"

info "Creating self-signed root certificate (3650 days)."
# shellcheck disable=SC2046
openssl req -config "$ROOT_CNF" -new -x509 -key "$R/private/root-ca.key" $(passin_root) \
  -sha384 -days 3650 -extensions v3_root -out "$R/root-ca.crt"

info "Creating the first root CRL (valid 365 days)."
# shellcheck disable=SC2046
openssl ca -config "$ROOT_CNF" -gencrl $(passin_root) -out "$R/crl/root-ca.crl" 2>/dev/null

ok "Root CA ready:  $R/root-ca.crt"
openssl x509 -in "$R/root-ca.crt" -noout -subject -dates
echo "SHA-256 fingerprint: $(fingerprint "$R/root-ca.crt")"
echo
warn "Write the fingerprint in the build log. Back up $R/private/root-ca.key to TWO encrypted USB sticks,"
warn "then power this VM off. Never copy the key anywhere else."
