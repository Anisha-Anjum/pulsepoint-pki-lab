#!/usr/bin/env bash
# =====================================================================
# expiry-check.sh — expiry warnings for certificates AND CRLs (R7).
# The 2025 outage happened because nobody watched an expiry date.
#
#   Certificates            CRLs (valid 7 days, re-issued daily)
#   > 30 days  OK           > 4 days  OK
#   <= 30      NOTICE       -
#   <= 14      WARNING      <= 4      WARNING   (no new CRL for 3 days)
#   <=  7      CRITICAL     <= 2      CRITICAL  (uploads stop when it expires)
#   <   0      EXPIRED      <  0      EXPIRED
#
# Usage:
#   expiry-check.sh                 # CA certs + every VALID cert in the CA db + CRLs
#   expiry-check.sh file1.crt ...   # only the given certificate / CRL files
# Cron (daily 08:00):  0 8 * * *  root  PKI_HOME=/opt/pulsepoint /path/expiry-check.sh
# Exit code 1 if anything is WARNING or worse (so cron/monitoring can e-mail).
# =====================================================================
source "$(dirname "$0")/../common.sh"
mkdir -p "$LOG_DIR"

files=()
if (( $# > 0 )); then
  files=("$@")
else
  I="$PKI_HOME/issuing-ca"
  for f in "$I/root-ca.crt" "$I/issuing-ca.crt" "$I/crl/root-ca.crl" "$I/crl/issuing-ca.crl"; do
    [[ -f "$f" ]] && files+=("$f")
  done
  if [[ -f "$I/index.txt" ]]; then
    # index.txt is tab-separated with an EMPTY field for valid certs, so use awk
    while IFS='|' read -r status serial; do
      if [[ "$status" == V && -f "$I/newcerts/$serial.pem" ]]; then files+=("$I/newcerts/$serial.pem"); fi
    done < <(awk -F'\t' '{print $1"|"$4}' "$I/index.txt")
  fi
fi

worst=0
now_s=$(date -u +%s)
printf '%-10s %6s  %-24s %s\n' STATUS DAYS EXPIRES NAME
for f in "${files[@]}"; do
  if end=$(openssl x509 -in "$f" -noout -enddate 2>/dev/null); then
    end="${end#notAfter=}"; kind=cert
    name="$(openssl x509 -in "$f" -noout -subject -nameopt multiline | grep commonName | sed 's/.*= //')"
  elif end=$(openssl crl -in "$f" -noout -nextupdate 2>/dev/null); then
    end="${end#nextUpdate=}"; kind=crl
    name="CRL of $(openssl crl -in "$f" -noout -issuer -nameopt multiline | grep commonName | sed 's/.*= //')"
  else
    warn "not a certificate or CRL: $f"; continue
  fi
  end_s=$(date -u -d "$end" +%s)
  days=$(( (end_s - now_s) / 86400 ))
  if [[ $kind == crl ]]; then crit=2; warn_d=4; note=-1; else crit=7; warn_d=14; note=30; fi
  if   (( end_s < now_s ));  then st=EXPIRED;  lvl=4
  elif (( days <= crit ));   then st=CRITICAL; lvl=3
  elif (( days <= warn_d )); then st=WARNING;  lvl=2
  elif (( days <= note ));   then st=NOTICE;   lvl=1
  else                            st=OK;       lvl=0
  fi
  (( lvl > worst )) && worst=$lvl
  printf '%-10s %6s  %-24s %s\n' "$st" "$days" "$(date -u -d "$end" +'%Y-%m-%d %H:%M UTC')" "$name"
  if (( lvl >= 1 )); then
    echo "$(now) EXPIRY $st $kind \"$name\" expires $end ($days days)" >> "$LOG_DIR/expiry.log"
  fi
  if (( lvl >= 2 )); then alert "EXPIRY $st: $kind \"$name\" expires in $days days ($f)"; fi
done
(( worst >= 2 )) && exit 1 || exit 0
