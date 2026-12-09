#!/usr/bin/env bash
# =====================================================================
# pki-selftest.sh — builds a THROW-AWAY copy of the whole PulsePoint PKI in a
# temp folder and runs the PKI / TLS / mTLS tests against it with
# `openssl s_server` + curl on localhost.
#
# Purpose: check the scripts and the certificate profiles BEFORE you build
# the real lab, and re-check after every change (regression test).
# The real demonstration tests run against nginx on the lab-server (Phase 4–5).
#
# Usage:  ./tests/pki-selftest.sh           (needs: bash, openssl 3, curl)
# Nothing outside the temp folder is touched. Passphrases here are TEST-ONLY.
# =====================================================================
set -uo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
S="$REPO/pki/scripts"
export PKI_HOME; PKI_HOME="$(mktemp -d /tmp/pulsepoint-selftest.XXXX)"
export LOG_DIR="$PKI_HOME/logs"
export ROOT_CA_PASS="selftest-root-only" ISSUING_CA_PASS="selftest-issuing-only" CEREMONY_CONFIRM=yes
W="$PKI_HOME/work"; mkdir -p "$W"
PORT=18443
SERVER_PID=""

pass=0; fail=0; RESULTS=()
record() {  # record <TC-id> <description> <PASS|FAIL> [detail]
  RESULTS+=("$(printf '%-6s %-4s %s' "$1" "$3" "$2${4:+  — $4}")")
  if [[ "$3" == PASS ]]; then pass=$((pass+1)); else fail=$((fail+1)); fi
}
expect_ok()   { local id="$1" d="$2"; shift 2; if out=$("$@" 2>&1); then record "$id" "$d" PASS; else record "$id" "$d" FAIL "$(echo "$out" | tail -1)"; fi; }
expect_fail() { local id="$1" d="$2"; shift 2; if out=$("$@" 2>&1); then record "$id" "$d" FAIL "was accepted"; else record "$id" "$d" PASS "$(echo "$out" | grep -m1 -oE '(error [0-9]+ at [0-9]+ depth lookup: .*|REFUSED.*|OUT-OF-POLICY.*|alert [a-z ]+|curl: \([0-9]+\).*)' | cut -c1-90)"; fi; }
section() { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
cleanup() { [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" 2>/dev/null; }
trap cleanup EXIT

# ---------------------------------------------------------------------
section "Build: offline root, issuing CA, ceremony"
"$S/root-ca/01-root-init.sh"            >/dev/null || { echo "root init failed"; exit 1; }
"$S/issuing-ca/02-issuing-csr.sh"       >/dev/null || { echo "issuing csr failed"; exit 1; }
"$S/root-ca/03-root-sign-issuing.sh" "$PKI_HOME/issuing-ca/csr/issuing-ca.csr" >/dev/null || { echo "ceremony failed"; exit 1; }
"$S/issuing-ca/04-issuing-install.sh" "$PKI_HOME/root-ca/certs/issuing-ca.crt" \
     "$PKI_HOME/root-ca/root-ca.crt" "$PKI_HOME/root-ca/crl/root-ca.crl" >/dev/null || { echo "install failed"; exit 1; }
P="$PKI_HOME/publish"; ROOT="$P/root-ca.crt"; CHAIN="$P/ca-chain.crt"; ICA="$P/issuing-ca.crt"
echo "root + issuing CA ready in $PKI_HOME"

# ---------------------------------------------------------------------
section "Build: device keys + CSRs (keys stay on the 'device')"
cd "$W"
for n in portal.pulsepoint.test upload.pulsepoint.test branch-mirpur-pc01.pulsepoint.test \
         branch-uttara-pc01.pulsepoint.test; do "$S/device/make-csr.sh" "$n" >/dev/null; done
DEVICE_KEY_PASS=selftest-signer "$S/device/make-csr.sh" dr.farhana.rahman@pulsepoint.test --encrypt >/dev/null
openssl req -new -newkey rsa:2048 -nodes -keyout weak.key -subj "/CN=weak" -out weak.csr 2>/dev/null

req() {  # req <file> <REQ_ID> <TYPE> <NAME> <CSR> <requester> <a1> <a2> <callback> [display]
  { echo "REQ_ID=$2"; echo "TYPE=$3"; echo "NAME=$4"; echo "CSR=$5"; echo "REQUESTER=$6"
    echo "APPROVER_1=$7"; echo "APPROVER_2=$8"; echo "CALLBACK_VERIFIED=$9"
    [[ -n "${10:-}" ]] && echo "DISPLAY_NAME=${10}"; echo "REASON=selftest"; } > "$1"
}

section "Issue through policy (issue.sh)"
req r1.req REQ-2026-001 server portal.pulsepoint.test             portal.pulsepoint.test.csr             it.officer1 it.officer2 md yes
req r2.req REQ-2026-002 server upload.pulsepoint.test             upload.pulsepoint.test.csr             it.officer1 it.officer2 md yes
req r3.req REQ-2026-003 branch branch-mirpur-pc01.pulsepoint.test branch-mirpur-pc01.pulsepoint.test.csr it.officer1 it.officer2 md yes
req r4.req REQ-2026-004 branch branch-uttara-pc01.pulsepoint.test branch-uttara-pc01.pulsepoint.test.csr it.officer1 it.officer2 md yes
req r5.req REQ-2026-005 signer dr.farhana.rahman@pulsepoint.test   dr.farhana.rahman_at_pulsepoint.test.csr it.officer1 lab.director it.officer2 yes "Dr Farhana Rahman"
for r in r1 r2 r3 r4 r5; do "$S/issuing-ca/issue.sh" "$r.req" >/dev/null || echo "issue $r FAILED"; done
C="$PKI_HOME/issuing-ca/certs"
cp "$C/portal.pulsepoint.test.crt" "$C/upload.pulsepoint.test.crt" "$C/branch-mirpur-pc01.pulsepoint.test.crt" \
   "$C/branch-uttara-pc01.pulsepoint.test.crt" "$C/dr.farhana.rahman_at_pulsepoint.test.crt" "$W/"
cat upload.pulsepoint.test.crt "$ICA" > upload-fullchain.crt
ls -1 "$C"

# ---------------------------------------------------------------------
section "R4 — chain, hostname, key-usage limits"
expect_ok   TC-01 "Valid chain portal->issuing->root accepted (sslserver, hostname)" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslserver -verify_hostname portal.pulsepoint.test portal.pulsepoint.test.crt
# an attacker's own CA
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout evilca.key -subj "/CN=Evil Lab CA" -days 30 -out evilca.crt 2>/dev/null
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout evil-portal.key -subj "/CN=portal.pulsepoint.test" -out evil-portal.csr 2>/dev/null
printf 'subjectAltName=DNS:portal.pulsepoint.test\nextendedKeyUsage=serverAuth\n' > evil.ext
openssl x509 -req -in evil-portal.csr -CA evilca.crt -CAkey evilca.key -CAcreateserial -days 30 -extfile evil.ext -out evil-portal.crt 2>/dev/null
expect_fail TC-02 "Server cert from an untrusted CA rejected" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslserver evil-portal.crt
expect_fail TC-03 "Hostname mismatch rejected (portal cert presented for upload)" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslserver -verify_hostname upload.pulsepoint.test portal.pulsepoint.test.crt
expect_fail TC-05 "Branch CLIENT cert used as a SERVER cert rejected (EKU)" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslserver branch-mirpur-pc01.pulsepoint.test.crt
expect_fail TC-05b "Signing cert used as a TLS server cert rejected (EKU)" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslserver dr.farhana.rahman_at_pulsepoint.test.crt
expect_ok   TC-05c "Pathologist signing cert chains to root (smimesign purpose)" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose smimesign dr.farhana.rahman_at_pulsepoint.test.crt

# ---------------------------------------------------------------------
section "Wrong issuance + AI-driven threat (issue.sh policy gate)"
req n1.req REQ-2026-090 server portal.pulsepoint.test portal.pulsepoint.test.csr it.officer1 md md yes
expect_fail TC-04 "Issuance with only ONE distinct approver refused + alert" "$S/issuing-ca/issue.sh" n1.req
req n2.req REQ-2026-091 server portal.pulsepoint.test portal.pulsepoint.test.csr it.officer1 it.officer1 md yes
expect_fail TC-04b "Requester approving own request refused" "$S/issuing-ca/issue.sh" n2.req
req n3.req REQ-2026-092 server login.onlinebank.example portal.pulsepoint.test.csr it.officer1 it.officer2 md yes
expect_fail TC-04c "Name outside the allow-list (fake bank) refused" "$S/issuing-ca/issue.sh" n3.req
req n4.req REQ-2026-093 server portal.pulsepoint.test weak.csr it.officer1 it.officer2 md yes
expect_fail TC-04d "RSA-2048 CSR below policy minimum refused" "$S/issuing-ca/issue.sh" n4.req
expect_fail TC-04e "Replay of an already-used request ID refused" "$S/issuing-ca/issue.sh" r1.req
# Role-play: "MD" phones at 2 a.m. (cloned voice) — one approver, no call-back
req ai.req REQ-2026-099 server portal.pulsepoint.test portal.pulsepoint.test.csr it.officer1 md it.officer2 no
expect_fail TC-13 "AI role-play: urgent 'MD' request without call-back refused + alert" "$S/issuing-ca/issue.sh" ai.req

# Defence in depth: someone bypasses issue.sh and uses the CA key directly
export CERT_SAN="DNS:login.onlinebank.example"
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout rogue.key -subj "/CN=login.onlinebank.example" -out rogue.csr 2>/dev/null
openssl ca -config "$REPO/pki/config/issuing-ca.cnf" -batch -passin env:ISSUING_CA_PASS -extensions server_cert \
   -days 90 -subj "/CN=login.onlinebank.example" -in rogue.csr -out rogue.crt >/dev/null 2>&1
export CERT_SAN="DNS:unused.pulsepoint.test"
expect_fail TC-20 "Rogue cert for a real-looking domain fails validation (name constraints)" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslserver rogue.crt
expect_fail TC-20b "Issuance-log audit raises alert for the rogue cert (X4)" "$S/issuing-ca/audit-issuance.sh"

# ---------------------------------------------------------------------
section "Expiry (R7)"
cp "$REPO/pki/config/issuing-ca.cnf" "$W/x.cnf"
mk_dated() {  # mk_dated <name> <start> <end>  — test certs made directly with the CA key
  "$S/device/make-csr.sh" "$1" >/dev/null 2>&1
  CERT_SAN="DNS:$1" openssl ca -config "$REPO/pki/config/issuing-ca.cnf" -batch -passin env:ISSUING_CA_PASS \
    -extensions branch_client_cert -startdate "$2" -enddate "$3" -subj "/CN=$1" -in "$1.csr" -out "$1.crt" >/dev/null 2>&1
}
mk_dated branch-dhanmondi-pc01.pulsepoint.test 20250101000000Z 20250201000000Z          # expired
mk_dated branch-dhanmondi-pc02.pulsepoint.test "$(date -u +%Y%m%d%H%M%SZ)" "$(date -u -d '+5 days' +%Y%m%d%H%M%SZ)"  # 5 days left
expect_fail TC-06 "Expired certificate rejected" \
  openssl verify -CAfile "$ROOT" -untrusted "$ICA" -purpose sslclient branch-dhanmondi-pc01.pulsepoint.test.crt
if out=$("$S/issuing-ca/expiry-check.sh" branch-dhanmondi-pc02.pulsepoint.test.crt portal.pulsepoint.test.crt 2>&1); then
  record TC-08 "Expiry warning raised for cert with 5 days left" FAIL "no warning"
else
  echo "$out" | grep -q CRITICAL && record TC-08 "Expiry warning raised for cert with 5 days left" PASS "CRITICAL + alert logged" \
                                   || record TC-08 "Expiry warning raised" FAIL "$out"
fi

# ---------------------------------------------------------------------
section "Revocation (R7) — revoke branch-uttara via dual approval"
SER="$(openssl x509 -in branch-uttara-pc01.pulsepoint.test.crt -noout -serial | cut -d= -f2)"
printf 'REQ_ID=REQ-2026-050\nSERIAL=%s\nREASON=keyCompromise\nREQUESTER=it.officer1\nAPPROVER_1=it.officer2\nAPPROVER_2=md\nCALLBACK_VERIFIED=yes\n' "$SER" > rv.req
"$S/issuing-ca/revoke.sh" rv.req >/dev/null 2>&1 || echo "revoke failed"
printf 'REQ_ID=REQ-2026-051\nSERIAL=%s\nREASON=keyCompromise\nREQUESTER=md\nAPPROVER_1=md\nAPPROVER_2=md\nCALLBACK_VERIFIED=no\n' \
   "$(openssl x509 -in portal.pulsepoint.test.crt -noout -serial | cut -d= -f2)" > rv-ai.req
expect_fail TC-13b "AI role-play: 'urgent' revocation of the portal cert by one person refused" "$S/issuing-ca/revoke.sh" rv-ai.req
cat "$CHAIN" "$P/crl-bundle.pem" > trust+crl.pem
expect_fail TC-07 "Revoked certificate rejected (CRL check)" \
  openssl verify -crl_check_all -CAfile trust+crl.pem -purpose sslclient branch-uttara-pc01.pulsepoint.test.crt
expect_ok   TC-07b "Non-revoked branch cert still accepted with CRL check" \
  openssl verify -crl_check_all -CAfile trust+crl.pem -purpose sslclient branch-mirpur-pc01.pulsepoint.test.crt

# ---------------------------------------------------------------------
section "Mutual TLS upload endpoint (R6) — openssl s_server stands in for nginx"
start_server() {  # start_server [extra s_server args...]
  cleanup
  openssl s_server -accept "$PORT" -www -cert upload.pulsepoint.test.crt -key upload.pulsepoint.test.key \
    -cert_chain "$ICA" -CAfile trust+crl.pem -Verify 2 -verify_return_error -crl_check_all \
    -no_ssl3 -no_tls1 -no_tls1_1 "$@" >"$W/s_server.log" 2>&1 &
  SERVER_PID=$!; sleep 0.7
}
up() {  # up <cert> <key> [curl args]
  local c="$1" k="$2"; shift 2
  curl -sS --fail --noproxy "*" --max-time 5 --cacert "$ROOT" --resolve "upload.pulsepoint.test:$PORT:127.0.0.1" \
       ${c:+--cert "$c"} ${k:+--key "$k"} "$@" "https://upload.pulsepoint.test:$PORT/" -o /dev/null
}
start_server -ciphersuites TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256 \
             -cipher 'ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-ECDSA-CHACHA20-POLY1305'
expect_ok   TC-14 "Upload with valid branch-mirpur client cert accepted" up branch-mirpur-pc01.pulsepoint.test.crt branch-mirpur-pc01.pulsepoint.test.key
expect_fail TC-15 "Upload with NO client certificate refused"            up "" ""
expect_fail TC-16 "Upload with cert from an UNTRUSTED CA refused"        up evil-portal.crt evil-portal.key
expect_fail TC-17 "Upload with EXPIRED client cert refused"              up branch-dhanmondi-pc01.pulsepoint.test.crt branch-dhanmondi-pc01.pulsepoint.test.key
expect_fail TC-18 "Upload with REVOKED client cert refused"              up branch-uttara-pc01.pulsepoint.test.crt branch-uttara-pc01.pulsepoint.test.key
expect_fail TC-19 "Upload with WRONG-TYPE cert (server cert as client) refused" up portal.pulsepoint.test.crt portal.pulsepoint.test.key

section "Downgrade (R5)"
# The client is made to behave like the OLD branch PC (@SECLEVEL=0 lets it offer
# TLS 1.0 and old suites), so a refusal proves OUR SERVER refused, not the client.
LEGACY="DEFAULT:@SECLEVEL=0"
expect_ok   TC-09 "TLS 1.0 from a legacy client refused by the server (alert: protocol version)" \
  bash -c "openssl s_client -connect 127.0.0.1:$PORT -tls1 -cipher '$LEGACY' </dev/null 2>&1 | grep -q 'alert protocol version'"
expect_ok   TC-10 "TLS 1.2 + weak suite AES128-SHA (no forward secrecy) refused (alert: handshake failure)" \
  bash -c "openssl s_client -connect 127.0.0.1:$PORT -tls1_2 -cipher 'AES128-SHA:@SECLEVEL=0' </dev/null 2>&1 | grep -q 'alert handshake failure'"
expect_ok   TC-10b "TLS 1.3 negotiated by a modern client" \
  bash -c "openssl s_client -connect 127.0.0.1:$PORT -CAfile '$ROOT' -servername upload.pulsepoint.test -cert branch-mirpur-pc01.pulsepoint.test.crt -key branch-mirpur-pc01.pulsepoint.test.key </dev/null 2>&1 | grep -q 'TLSv1.3'"

# ---------------------------------------------------------------------
section "Results"
printf '%s\n' "${RESULTS[@]}"
echo
echo "PASS: $pass   FAIL: $fail"
echo "Logs: $LOG_DIR  (alerts.log, issuance.log, revocation.log, expiry.log)"
echo "--- last alerts ---"; tail -n 5 "$LOG_DIR/alerts.log" 2>/dev/null
[[ "${KEEP:-0}" == 1 ]] && echo "Kept temp PKI at $PKI_HOME" || rm -rf "$PKI_HOME"
(( fail == 0 ))
