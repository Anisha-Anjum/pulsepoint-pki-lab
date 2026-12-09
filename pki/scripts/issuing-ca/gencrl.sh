#!/usr/bin/env bash
# Generate a fresh issuing-CA CRL (valid 7 days) and rebuild the public
# bundle that the lab-server needs. Run daily from cron and after every
# revocation:   0 2 * * *  root  PKI_HOME=/opt/pulsepoint /path/gencrl.sh
#
# Output ($PKI_HOME/publish/):
#   root-ca.crt        trust anchor (install in lab browsers / clients)
#   issuing-ca.crt     intermediate
#   ca-chain.crt       issuing + root  (nginx ssl_client_certificate)
#   crl-bundle.pem     root CRL + issuing CRL  (nginx ssl_crl; both are needed)
#   root-ca.crl, issuing-ca.crl   DER copies for http://crl.pulsepoint.test/
source "$(dirname "$0")/../common.sh"

I="$PKI_HOME/issuing-ca"
P="$PKI_HOME/publish"
mkdir -p "$P"

# shellcheck disable=SC2046
openssl ca -config "$ISSUING_CNF" -gencrl $(passin_issuing) -crlexts crl_ext \
  -out "$I/crl/issuing-ca.crl" 2>/dev/null

umask 022
cp "$I/root-ca.crt"    "$P/root-ca.crt"
cp "$I/issuing-ca.crt" "$P/issuing-ca.crt"
cat "$I/issuing-ca.crt" "$I/root-ca.crt" > "$P/ca-chain.crt"
cat "$I/crl/root-ca.crl" "$I/crl/issuing-ca.crl" > "$P/crl-bundle.pem"
openssl crl -in "$I/crl/root-ca.crl"    -outform DER -out "$P/root-ca.crl"
openssl crl -in "$I/crl/issuing-ca.crl" -outform DER -out "$P/issuing-ca.crl"

ok "CRL generated: $(openssl crl -in "$I/crl/issuing-ca.crl" -noout -nextupdate)"
echo "Revoked entries: $(grep -c '^R' "$I/index.txt" || true)"
echo "Copy $P/* to the lab-server (/etc/nginx/pki/) and run: sudo nginx -s reload"
