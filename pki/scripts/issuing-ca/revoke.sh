#!/usr/bin/env bash
# =====================================================================
# revoke.sh — revoke a certificate after dual approval, then publish a new CRL.
#
# Request file fields:
#   REQ_ID=REQ-2026-050  SERIAL=<hex serial>  REASON=keyCompromise
#   REQUESTER=..  APPROVER_1=..  APPROVER_2=..  CALLBACK_VERIFIED=yes
# REASON: keyCompromise | superseded | cessationOfOperation | affiliationChanged
#
# Dual approval also applies to revocation: an attacker with a cloned voice
# must not be able to knock the portal or a branch offline during an emergency
# (AI-driven threat, spec §8).
#
# Usage:  sudo PKI_HOME=/opt/pulsepoint ./revoke.sh requests/REQ-2026-050.req
# =====================================================================
source "$(dirname "$0")/../common.sh"

REQ_FILE="${1:-}"; [[ -f "$REQ_FILE" ]] || die "Usage: $0 <revocation-request.req>"
I="$PKI_HOME/issuing-ca"
mkdir -p "$LOG_DIR"; touch "$LOG_DIR/revocation.log"

declare -A R=()
refuse() { alert "REFUSED revocation ${R[REQ_ID]:-?} ($REQ_FILE): $*"; exit 2; }

while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%%#*}"; line="$(echo "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [[ -z "$line" ]] && continue
  k="$(echo "${line%%=*}" | tr -d '[:space:]')"; v="$(echo "${line#*=}" | sed 's/^[[:space:]]*//')"
  [[ " REQ_ID SERIAL REASON REQUESTER APPROVER_1 APPROVER_2 CALLBACK_VERIFIED NOTE " == *" $k "* ]] || refuse "unknown field '$k'"
  [[ "$v" =~ ^[A-Za-z0-9\ .@_:/,-]*$ ]] || refuse "illegal characters in $k"
  R[$k]="$v"
done < "$REQ_FILE"

for f in REQ_ID SERIAL REASON REQUESTER APPROVER_1 APPROVER_2 CALLBACK_VERIFIED; do
  [[ -n "${R[$f]:-}" ]] || refuse "missing field $f"
done
case "${R[REASON]}" in keyCompromise|superseded|cessationOfOperation|affiliationChanged) ;; *) refuse "reason not allowed";; esac

role_of() { grep -E "^$1[[:space:]]*:" "$POLICY_DIR/approvers.txt" | head -1 | cut -d: -f2 | tr -d '[:space:]'; }
A1="${R[APPROVER_1]}"; A2="${R[APPROVER_2]}"; RQ="${R[REQUESTER]}"
[[ "$A1" != "$A2" ]] || refuse "the two approvers must be different people"
[[ "$A1" != "$RQ" && "$A2" != "$RQ" ]] || refuse "requester may not approve their own revocation"
[[ -n "$(role_of "$A1")" && -n "$(role_of "$A2")" ]] || refuse "approver not registered"
[[ "$(role_of "$A1")" == it-officer || "$(role_of "$A2")" == it-officer ]] || refuse "an IT officer must approve revocations"
[[ "${R[CALLBACK_VERIFIED]}" == yes ]] || refuse "no call-back on known numbers"

SERIAL="$(echo "${R[SERIAL]}" | tr 'a-f' 'A-F')"
CERT="$I/newcerts/$SERIAL.pem"
[[ -f "$CERT" ]] || refuse "no certificate with serial $SERIAL in the CA database"
SUBJ="$(openssl x509 -in "$CERT" -noout -subject)"

# shellcheck disable=SC2046
openssl ca -config "$ISSUING_CNF" $(passin_issuing) -revoke "$CERT" -crl_reason "${R[REASON]}" 2>/dev/null \
  || refuse "openssl ca -revoke failed (already revoked?)"
echo "$(now)|${R[REQ_ID]}|$SERIAL|${R[REASON]}|$SUBJ|requester=$RQ|approvers=$A1,$A2" >> "$LOG_DIR/revocation.log"
ok "Revoked serial $SERIAL ($SUBJ), reason ${R[REASON]}"

"$SCRIPTS_DIR/issuing-ca/gencrl.sh"

if [[ "${R[REASON]}" == keyCompromise ]]; then
  warn "KEY COMPROMISE checklist (Key Management Plan, R9):"
  warn "  1. Copy the new CRL to the lab-server and reload nginx NOW."
  warn "  2. Issue a replacement certificate from a NEW key pair (new CSR, new request ID)."
  warn "  3. Notify: IT officers, lab director, affected branch / pathologist; record in the incident log."
  warn "  4. If a signing key: list reports signed since the suspected compromise and ask recipients to re-verify."
fi
