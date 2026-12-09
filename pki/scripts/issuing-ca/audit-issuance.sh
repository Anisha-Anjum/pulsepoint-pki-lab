#!/usr/bin/env bash
# =====================================================================
# audit-issuance.sh — detect certificates issued OUTSIDE the policy (X4).
#
# Compares the CA database (index.txt) with the approved issuance log.
# Raises an ALERT for any certificate that
#   * is not in logs/issuance.log (someone ran `openssl ca` by hand, or the
#     CA key was used by an attacker on this machine), or
#   * has a validity longer than its profile allows, or
#   * has a name outside the pulsepoint.test namespace.
# Run every 5 minutes from cron:  */5 * * * * root PKI_HOME=/opt/pulsepoint /path/audit-issuance.sh
# Exit code 1 if any alert was raised.
# =====================================================================
source "$(dirname "$0")/../common.sh"

I="$PKI_HOME/issuing-ca"
[[ -f "$I/index.txt" ]] || die "No CA database at $I/index.txt"
touch "$LOG_DIR/issuance.log"

found=0; checked=0
# index.txt is tab-separated with an EMPTY field for valid certs, so use awk
while IFS='|' read -r status serial subject; do
  checked=$((checked+1))
  cert="$I/newcerts/$serial.pem"
  problems=()
  grep -q "|$serial|" "$LOG_DIR/issuance.log" || problems+=("not in the approved issuance log")
  if [[ -f "$cert" ]]; then
    nb=$(date -u -d "$(openssl x509 -in "$cert" -noout -startdate | cut -d= -f2)" +%s)
    na=$(date -u -d "$(openssl x509 -in "$cert" -noout -enddate   | cut -d= -f2)" +%s)
    life=$(( (na - nb) / 86400 ))
    eku="$(openssl x509 -in "$cert" -noout -ext extendedKeyUsage 2>/dev/null | tail -n +2)"
    max=365; [[ "$eku" == *"TLS Web Server"* ]] && max=90
    (( life <= max )) || problems+=("validity $life days exceeds policy maximum $max")
    sans="$(openssl x509 -in "$cert" -noout -ext subjectAltName 2>/dev/null | tail -n +2 | tr ',' '\n' | sed 's/^[[:space:]]*//')"
    while read -r s; do
      [[ -z "$s" ]] && continue
      v="${s#*:}"
      [[ "$v" == *pulsepoint.test ]] || problems+=("name '$s' outside pulsepoint.test")
    done <<< "$sans"
  else
    problems+=("certificate file missing from newcerts/")
  fi
  if (( ${#problems[@]} > 0 )); then
    found=$((found+1))
    alert "OUT-OF-POLICY certificate serial $serial ($subject, status $status): $(IFS='; '; echo "${problems[*]}")"
  fi
done < <(awk -F'\t' '{print $1"|"$4"|"$6}' "$I/index.txt")

if (( found == 0 )); then ok "Audit: $checked certificate(s) checked, all issued through policy."; exit 0; fi
warn "Audit: $found of $checked certificate(s) out of policy — investigate (possible CA key misuse)."
exit 1
