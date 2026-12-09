# A7 — Test cases

Status: ✅ passes in `tests/pki-selftest.sh` (openssl s_server stand-in) · 🔜 to be re-run against nginx on lab-server for the demo · ⬜ not built yet.
Minimum by category (spec §7): chain 3 · wrong issuance 2 · expiry/revocation 3 · downgrade 2 · report signing 2 · AI 1 = 13.

| ID | Req. | Threat | Test | Expected | Observed | Evidence | Status |
|---|---|---|---|---|---|---|---|
| TC-01 | R4/R5 | T-06 | Valid chain portal→issuing→root, hostname OK | Accepted | `OK` | | ✅ 🔜 |
| TC-02 | R4 | T-06 | Server cert from an attacker's CA | Rejected | error 20 unable to get local issuer | | ✅ 🔜 |
| TC-03 | R5 | T-07 | Portal cert presented for `upload` name | Rejected | error 62 hostname mismatch | | ✅ 🔜 |
| TC-04 | R4 | T-01 | Issue with only one distinct approver | Refused + ALERT | REFUSED … approvers must be different | | ✅ |
| TC-04b | R4 | T-01 | Requester approves own request | Refused + ALERT | REFUSED | | ✅ |
| TC-04c | R4 | T-01 | Request for a name not on allow-list (fake bank) | Refused + ALERT | REFUSED | | ✅ |
| TC-04d | R4 | T-01 | RSA-2048 CSR | Refused | REFUSED (min 3072) | | ✅ |
| TC-04e | R4 | T-01 | Replay of used request ID | Refused | REFUSED (replay) | | ✅ |
| TC-05 | R4 | T-01 | Branch client cert used as server cert | Rejected | error 26 unsuitable purpose | | ✅ 🔜 |
| TC-05b | R4 | T-01 | Signing cert used as server cert | Rejected | error 26 | | ✅ |
| TC-06 | R7 | T-02 | Expired certificate | Rejected | error 10 certificate has expired | | ✅ 🔜 |
| TC-07 | R7 | T-03 | Revoked certificate after `revoke.sh` | Rejected | error 23 certificate revoked | | ✅ 🔜 |
| TC-08 | R7 | T-02/T-14 | Cert with 5 days left | CRITICAL warning + alert | CRITICAL | | ✅ 🔜 |
| TC-09 | R5 | T-04 | Legacy client offers only TLS 1.0 | Refused | alert protocol version | | ✅ 🔜 |
| TC-10 | R5 | T-04 | TLS 1.2 with AES128-SHA (no FS) | Refused | alert handshake failure | | ✅ 🔜 |
| TC-10b | R5 | T-04 | Modern client | TLS 1.3 | TLSv1.3 | | ✅ 🔜 |
| TC-11 | R8 | T-09 | Genuine signed PDF | Signature valid | | | ⬜ Phase 6 |
| TC-12 | R8 | T-09 | Edited copy of signed PDF | Signature invalid | | | ⬜ Phase 6 |
| TC-12b | R8 | T-10 | Report signed with a revoked key | Flagged | | | ⬜ Phase 6 |
| TC-13 | R13 | T-11 | Role-play: "MD" urgent request, no call-back | Refused + ALERT | REFUSED (no call-back) | | ✅ |
| TC-13b | R13 | T-11 | Role-play: one person "urgently" revokes portal cert | Refused + ALERT | REFUSED | | ✅ |
| TC-14 | R6 | T-08 | Upload with valid branch cert | Accepted, logged | HTTP 200 | | ✅ 🔜 |
| TC-15 | R6 | T-08 | Upload with no client cert | Refused, logged, nothing stored | TLS alert: certificate required | | ✅ 🔜 |
| TC-16 | R6 | T-06 | Upload with cert from untrusted CA | Refused, logged | unknown CA | | ✅ 🔜 |
| TC-17 | R6 | T-02 | Upload with expired client cert | Refused, logged | certificate expired | | ✅ 🔜 |
| TC-18 | R6 | T-03 | Upload with revoked client cert | Refused, logged | certificate revoked | | ✅ 🔜 |
| TC-19 | R6 | T-01 | Upload with server cert (wrong type) | Refused, logged | unsupported certificate | | ✅ 🔜 |
| TC-20 | R4 | T-12 | Cert for foreign domain made directly with CA key | Fails validation | error 47 permitted subtree violation | | ✅ |
| TC-20b | X4 | T-12/T-16 | Audit after out-of-policy issuance | ALERT | OUT-OF-POLICY … | | ✅ |
| TC-21 | R9 | T-05 | Portal key only on server, mode 600, not on share | Pass | | | ⬜ Phase 4 |
| TC-22 | R7 | T-14 | Upload queued during link outage, sent after | Delivered once, verified | | | ⬜ Phase 5 |
