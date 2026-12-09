#!/usr/bin/env bash
# STEP 4 — on the issuing-ca VM, after the ceremony.
# Installs the signed issuing certificate, builds the chain and CRL bundle,
# and publishes them to $PKI_HOME/publish (to be copied to the lab-server).
#
# Usage:  sudo PKI_HOME=/opt/pulsepoint ./04-issuing-install.sh issuing-ca.crt root-ca.crt root-ca.crl
source "$(dirname "$0")/../common.sh"

ICRT="${1:-}"; RCRT="${2:-}"; RCRL="${3:-}"
[[ -f "$ICRT" && -f "$RCRT" && -f "$RCRL" ]] || die "Usage: $0 <issuing-ca.crt> <root-ca.crt> <root-ca.crl>"
I="$PKI_HOME/issuing-ca"

# The certificate must match OUR private key (protects against a swapped file).
# shellcheck disable=SC2046
k_pub="$(openssl pkey -in "$I/private/issuing-ca.key" $(passin_issuing) -pubout)"
c_pub="$(openssl x509 -in "$ICRT" -noout -pubkey)"
[[ "$k_pub" == "$c_pub" ]] || die "Certificate does not match the issuing CA private key."
openssl verify -CAfile "$RCRT" "$ICRT" >/dev/null || die "Issuing cert does not chain to the root."

install -m 644 "$ICRT" "$I/issuing-ca.crt"
install -m 644 "$RCRT" "$I/root-ca.crt"
install -m 644 "$RCRL" "$I/crl/root-ca.crl"

"$SCRIPTS_DIR/issuing-ca/gencrl.sh"
ok "Issuing CA installed. Public files are in $PKI_HOME/publish/"
