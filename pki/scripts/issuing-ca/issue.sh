#!/usr/bin/env bash
# =====================================================================
# issue.sh — the ONLY approved way to issue a leaf certificate.
#
# Enforces the Certificate Policy before the CA key is touched:
#   1. request file is well-formed (no shell injection: it is parsed, never sourced)
#   2. type is server | branch | signer
#   3. the name is on the allow-list (policy/name-policy.txt)
#   4. TWO different registered approvers, neither of them the requester
#      (signer certs need the lab director; server/branch need an IT officer)
#   5. call-back on the approver's KNOWN number was done (AI-voice defence)
#   6. CSR signature valid; key is EC P-256/P-384 or RSA >= 3072
#   7. request ID not used before (no replay)
# Any failure -> refused + ALERT in logs/alerts.log.  Success -> one line in
# logs/issuance.log (make it append-only on the VM: sudo chattr +a issuance.log).
#
# Subject and SAN come from the approved request, NOT from the CSR.
#
# Usage:  sudo PKI_HOME=/opt/pulsepoint ./issue.sh requests/REQ-2026-001.req
# =====================================================================
source "$(dirname "$0")/../common.sh"

REQ_FILE="${1:-}"; [[ -f "$REQ_FILE" ]] || die "Usage: $0 <request-file.req>"
I="$PKI_HOME/issuing-ca"
mkdir -p "$LOG_DIR" "$PKI_HOME/publish/issued"
touch "$LOG_DIR/issuance.log"

declare -A R=()
refuse() { alert "REFUSED issuance ${R[REQ_ID]:-?} ($REQ_FILE): $*"; exit 2; }

# ---- 1. parse ---------------------------------------------------------
ALLOWED_KEYS="REQ_ID TYPE NAME DISPLAY_NAME CSR REQUESTER APPROVER_1 APPROVER_2 CALLBACK_VERIFIED REASON"
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%%#*}"; line="$(echo "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [[ -z "$line" ]] && continue
  [[ "$line" == *=* ]] || refuse "malformed line: $line"
  k="${line%%=*}"; v="${line#*=}"
  k="$(echo "$k" | tr -d '[:space:]')"; v="$(echo "$v" | sed 's/^[[:space:]]*//')"
  [[ " $ALLOWED_KEYS " == *" $k "* ]] || refuse "unknown field '$k'"
  [[ "$v" =~ ^[A-Za-z0-9\ .@_:/,-]*$ ]] || refuse "illegal characters in $k"
  R[$k]="$v"
done < "$REQ_FILE"

for f in REQ_ID TYPE NAME CSR REQUESTER APPROVER_1 APPROVER_2 CALLBACK_VERIFIED; do
  [[ -n "${R[$f]:-}" ]] || refuse "missing field $f"
done
[[ "${R[REQ_ID]}" =~ ^REQ-[0-9]{4}-[0-9]{3}$ ]] || refuse "REQ_ID must look like REQ-2026-001"

# ---- 2. type -> profile, lifetime --------------------------------------
case "${R[TYPE]}" in
  server) PROFILE=server_cert;        DAYS=90;  SAN="DNS:${R[NAME]}";   OU="Servers";     CN="${R[NAME]}" ;;
  branch) PROFILE=branch_client_cert; DAYS=365; SAN="DNS:${R[NAME]}";   OU="Branch Devices"; CN="${R[NAME]}" ;;
  signer) PROFILE=doc_signer_cert;    DAYS=365; SAN="email:${R[NAME]}"; OU="Pathology"
          [[ -n "${R[DISPLAY_NAME]:-}" ]] || refuse "signer request needs DISPLAY_NAME"
          [[ "${R[DISPLAY_NAME]}" =~ ^[A-Za-z\ .-]{3,64}$ ]] || refuse "bad DISPLAY_NAME"
          CN="${R[DISPLAY_NAME]}" ;;
  *) refuse "type '${R[TYPE]}' not allowed (server|branch|signer)";;
esac

# ---- 3. name allow-list ------------------------------------------------
regex="$(grep -E "^${R[TYPE]}[[:space:]]*:" "$POLICY_DIR/name-policy.txt" | head -1 | cut -d: -f2- | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
[[ -n "$regex" ]] || refuse "no name policy for type ${R[TYPE]}"
[[ "${R[NAME]}" =~ ^(${regex})$ ]] || refuse "name '${R[NAME]}' is not on the ${R[TYPE]} allow-list"

# ---- 4. dual approval / separation of duties ----------------------------
role_of() { grep -E "^$1[[:space:]]*:" "$POLICY_DIR/approvers.txt" | head -1 | cut -d: -f2 | tr -d '[:space:]'; }
A1="${R[APPROVER_1]}"; A2="${R[APPROVER_2]}"; RQ="${R[REQUESTER]}"
[[ "$A1" != "$A2" ]] || refuse "the two approvers must be different people"
[[ "$A1" != "$RQ" && "$A2" != "$RQ" ]] || refuse "requester '$RQ' may not approve their own request"
ROLE1="$(role_of "$A1")"; ROLE2="$(role_of "$A2")"
[[ -n "$ROLE1" ]] || refuse "approver '$A1' is not registered"
[[ -n "$ROLE2" ]] || refuse "approver '$A2' is not registered"
case "${R[TYPE]}" in
  signer) [[ "$ROLE1" == lab-director || "$ROLE2" == lab-director ]] || refuse "signer certificates need the lab director as an approver";;
  *)      [[ "$ROLE1" == it-officer   || "$ROLE2" == it-officer   ]] || refuse "an IT officer must approve ${R[TYPE]} certificates";;
esac

# ---- 5. out-of-band call-back --------------------------------------------
[[ "${R[CALLBACK_VERIFIED]}" == yes ]] || refuse "no call-back on the approvers' known numbers (CALLBACK_VERIFIED != yes)"

# ---- 6. CSR checks --------------------------------------------------------
CSR="${R[CSR]}"; [[ "$CSR" = /* ]] || CSR="$(dirname "$REQ_FILE")/$CSR"
[[ -f "$CSR" ]] || refuse "CSR file not found: ${R[CSR]}"
openssl req -in "$CSR" -noout -verify >/dev/null 2>&1 || refuse "CSR signature invalid"
csr_text="$(openssl req -in "$CSR" -noout -text)"
bits="$(echo "$csr_text" | grep -oE 'Public-Key: \([0-9]+ bit\)' | grep -oE '[0-9]+' | head -1)"
if echo "$csr_text" | grep -q 'id-ecPublicKey'; then
  echo "$csr_text" | grep -qE 'NIST CURVE: P-(256|384)' || refuse "EC key must be P-256 or P-384"
elif echo "$csr_text" | grep -q 'rsaEncryption'; then
  (( bits >= 3072 )) || refuse "RSA key too small ($bits bits, policy minimum 3072)"
else
  refuse "unsupported key algorithm"
fi

# ---- 7. replay ----------------------------------------------------------
grep -q "|${R[REQ_ID]}|" "$LOG_DIR/issuance.log" && refuse "request ID already used (replay)"

# ---- issue --------------------------------------------------------------
export CERT_SAN="$SAN"
OUT="$I/certs/${R[NAME]//@/_at_}.crt"
# shellcheck disable=SC2046
openssl ca -config "$ISSUING_CNF" -batch $(passin_issuing) -notext \
  -extensions "$PROFILE" -days "$DAYS" \
  -subj "/C=BD/O=PulsePoint Diagnostics Ltd (LAB)/OU=$OU/CN=$CN" \
  -in "$CSR" -out "$OUT" 2>/dev/null || refuse "openssl ca failed"

SERIAL="$(openssl x509 -in "$OUT" -noout -serial | cut -d= -f2)"
NOTAFTER="$(openssl x509 -in "$OUT" -noout -enddate | cut -d= -f2)"
FP="$(fingerprint "$OUT")"
echo "$(now)|${R[REQ_ID]}|$SERIAL|${R[TYPE]}|$CN|${R[NAME]}|$NOTAFTER|$FP|requester=$RQ|approvers=$A1,$A2" >> "$LOG_DIR/issuance.log"
install -m 644 "$OUT" "$PKI_HOME/publish/issued/$(basename "$OUT")"

ok "Issued ${R[TYPE]} certificate for ${R[NAME]}  (serial $SERIAL, valid $DAYS days)"
echo "   file: $OUT"
echo "   SHA-256: $FP"
