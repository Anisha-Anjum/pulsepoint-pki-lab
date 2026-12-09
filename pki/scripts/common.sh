#!/usr/bin/env bash
# Shared settings and helpers for the PulsePoint PKI scripts.
# Sourced by the other scripts; do not run directly.

set -euo pipefail
umask 077                                   # new files readable by owner only

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_PKI_DIR="$(cd "$SCRIPTS_DIR/.." && pwd)"

# Where the CA databases and keys live. On the lab VMs this is /opt/pulsepoint
# (outside the git repo, so keys can never be committed). Override for tests.
export PKI_HOME="${PKI_HOME:-/opt/pulsepoint}"
export CONFIG_DIR="${CONFIG_DIR:-$REPO_PKI_DIR/config}"
export POLICY_DIR="${POLICY_DIR:-$REPO_PKI_DIR/policy}"
export LOG_DIR="${LOG_DIR:-$PKI_HOME/logs}"

# issuing-ca.cnf references $ENV::CERT_SAN; OpenSSL needs it defined even
# when the current command does not use a leaf profile.
export CERT_SAN="${CERT_SAN:-DNS:unused.pulsepoint.test}"

ROOT_CNF="$CONFIG_DIR/root-ca.cnf"
ISSUING_CNF="$CONFIG_DIR/issuing-ca.cnf"

# Optional non-interactive passphrases (used ONLY by the automated self-test).
# In normal use these are unset and OpenSSL prompts for the passphrase.
passin_root()    { if [[ -n "${ROOT_CA_PASS:-}"    ]]; then echo "-passin env:ROOT_CA_PASS";    fi; }
passin_issuing() { if [[ -n "${ISSUING_CA_PASS:-}" ]]; then echo "-passin env:ISSUING_CA_PASS"; fi; }
passout_root()   { if [[ -n "${ROOT_CA_PASS:-}"    ]]; then echo "-pass env:ROOT_CA_PASS";      fi; }
passout_issuing(){ if [[ -n "${ISSUING_CA_PASS:-}" ]]; then echo "-pass env:ISSUING_CA_PASS";   fi; }

now()  { date -u +%Y-%m-%dT%H:%M:%SZ; }
info() { printf '\033[1;34m[INFO]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[ OK ]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }

# Append one line to the alert log (and print it). Never fails silently.
alert() {
  mkdir -p "$LOG_DIR"
  local line
  line="$(now) ALERT $*"
  echo "$line" >> "$LOG_DIR/alerts.log"
  printf '\033[1;31m[ALERT]\033[0m %s\n' "$*" >&2
}

# Create a CA directory skeleton (certs, crl, newcerts, private, index, serial).
init_ca_dir() {
  local d="$1"
  mkdir -p "$d"/{certs,crl,newcerts,private,csr}
  chmod 700 "$d/private"
  [[ -f "$d/index.txt" ]] || : > "$d/index.txt"
  [[ -f "$d/serial"    ]] || openssl rand -hex 16 > "$d/serial"     # random, non-guessable serials
  [[ -f "$d/crlnumber" ]] || echo 1000 > "$d/crlnumber"
}

# SHA-256 fingerprint of a certificate, colon-free.
fingerprint() { openssl x509 -in "$1" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':'; }
