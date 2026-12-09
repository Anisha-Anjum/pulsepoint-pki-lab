#!/usr/bin/env bash
# STEP 3 — SIGNING CEREMONY on the root-ca VM (two people present).
# Signs the issuing CA CSR for 5 years with pathlen:0 and name constraints,
# then refreshes the root CRL.
#
# Usage:  sudo PKI_HOME=/opt/pulsepoint ./03-root-sign-issuing.sh /path/to/issuing-ca.csr
source "$(dirname "$0")/../common.sh"

CSR="${1:-}"; [[ -f "$CSR" ]] || die "Usage: $0 <issuing-ca.csr>"
R="$PKI_HOME/root-ca"
OUT="$R/certs/issuing-ca.crt"

openssl req -in "$CSR" -noout -verify 2>/dev/null || die "CSR signature invalid."
echo "CSR subject : $(openssl req -in "$CSR" -noout -subject)"
echo "CSR SHA-256 : $(openssl req -in "$CSR" -outform DER | sha256sum | cut -d' ' -f1)"
if [[ -z "${CEREMONY_CONFIRM:-}" ]]; then
  read -r -p "Does the hash match what the issuing-CA operator read out? (yes/no) " ans
  [[ "$ans" == "yes" ]] || die "Ceremony aborted."
fi

# shellcheck disable=SC2046
openssl ca -config "$ROOT_CNF" -batch $(passin_root) -extensions v3_issuing \
  -days 1825 -in "$CSR" -out "$OUT" 2>/dev/null
# shellcheck disable=SC2046
openssl ca -config "$ROOT_CNF" -gencrl $(passin_root) -out "$R/crl/root-ca.crl" 2>/dev/null

openssl verify -CAfile "$R/root-ca.crt" "$OUT" >/dev/null || die "Verification of new issuing cert failed."
ok "Issuing CA certificate signed: $OUT"
openssl x509 -in "$OUT" -noout -subject -dates
echo "SHA-256 fingerprint: $(fingerprint "$OUT")"
warn "Copy ONLY these public files to the issuing-ca VM: $OUT, $R/root-ca.crt, $R/crl/root-ca.crl"
warn "Then power the root-ca VM off and record the ceremony in the build log."
