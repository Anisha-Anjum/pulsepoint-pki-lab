# 3. Threat model and risks (R3 · Template A3) — DRAFT v0.1

Method: STRIDE applied to each trust boundary (TB-1…TB-6 in Figure 1), two required attack trees (Figures C1, C2) plus the AI-driven attack tree (Figure C3), then a risk register.

**Rating:** Likelihood (L) and Impact (I) on 1–5. Risk = L × I → 1–6 Low · 8–12 Medium · 15–16 High · 20–25 Critical.

## 3.1 STRIDE per trust boundary

| Boundary | S — Spoofing | T — Tampering | R — Repudiation | I — Info disclosure | D — Denial of service | E — Elevation |
|---|---|---|---|---|---|---|
| TB-1 Internet ↔ portal | Fake portal with untrusted / look-alike cert (T-06) | Change report in transit | Patient denies download | Results read in transit; downgrade (T-04) | Expired portal cert = outage (T-02) | — |
| TB-2 Branch ↔ upload | Rogue device with shared password (T-08); MITM with own cert (T-06) | Change sample data in transit | Branch denies an upload (T-15) | Scanned forms intercepted over HTTP | Link drops; revoked/expired branch cert blocks uploads (T-14) | — |
| TB-3 DMZ ↔ core | Compromised portal app talks to LIMS | Change results in DB | — | Bulk results/NID leak | — | Web app → LIMS admin |
| TB-4 Core ↔ signing | Sign with another pathologist's key (T-10) | Edit PDF after signing (T-09) | Pathologist denies signing (T-15) | — | Signing key revoked at bad time | — |
| TB-5 PKI | Forged CSR / request (T-01) | Edit CA database or logs (T-16) | Operator denies issuing (T-16) | CA key theft (T-12, T-13) | CRL stale → everything rejected (T-14) | Issuing CA creates sub-CA (blocked by pathlen:0) |
| TB-6 Humans ↔ PKI | **AI-cloned voice / deepfake of MD or IT** (T-11) | — | "I never approved that" | IT sends key files on request (T-05, T-11) | Fake urgent revocation (T-11) | Insider issues to self (T-01) |

The three required attack classes are **T-01** (wrongly issued certificate), **T-02/T-03** (expired or revoked certificate still accepted) and **T-04** (protocol downgrade). The required extra threats chosen are **T-05 key theft**, **T-06 interception with an untrusted certificate** and **T-07 hostname mismatch** (we cover all three).

## 3.2 Risk register (A3)

| ID | Threat | Asset | L | I | Risk | Planned control | Test |
|---|---|---|---|---|---|---|---|
| T-01 | **Wrongly issued certificate**: insider or forged request gets a trusted cert for `portal` or for a foreign name | A-04, A-10 | 3 | 5 | 15 High | `issue.sh`: two registered approvers ≠ requester, name allow-list, replay check, subject/SAN from request not CSR; name constraints on issuing CA; issuance-log audit (X4) | TC-04, TC-04b–e, TC-20, TC-20b |
| T-02 | **Expired certificate** accepted, or expiry causes an outage (happened in 2025) | A-10, A-13 | 3 | 4 | 12 Medium | Clients/nginx reject expired certs; 30/14/7-day warnings for certs **and CRLs**; 90-day server certs force a practised renewal | TC-06, TC-08, TC-17 |
| T-03 | **Revoked certificate still accepted** (no CRL check, stale CRL, CRL for only one CA) | A-06, A-13 | 3 | 5 | 15 High | `ssl_crl` with root + issuing CRLs (check all); CRL valid 7 days, renewed daily; revoke → new CRL → reload in one script | TC-07, TC-18 |
| T-04 | **Protocol downgrade / weak cipher** (TLS 1.0 kept for old PC) | TLS sessions | 3 | 4 | 12 Medium | TLS 1.3 preferred, TLS 1.2 ECDHE+AEAD only, ≤1.1 disabled on every endpoint; TLS 1.3 downgrade sentinel; old PC behind branch relay | TC-09, TC-10, TC-10b |
| T-05 | **Key theft**: portal key copied from shared drive or sent on request | A-09, A-11 | 4 | 5 | 20 Critical | Keys generated on the server (`make-csr.sh`), mode 600, never on shares; SOP "keys are never sent"; rotation on suspicion | TC-21 (planned: key not on share, perms) |
| T-06 | **Interception with an untrusted certificate** on a branch link | A-19 | 3 | 5 | 15 High | Branch verifies server chain to our root + hostname; server requires branch cert from our CA | TC-02, TC-16 |
| T-07 | **Hostname mismatch** accepted | TLS sessions | 2 | 4 | 8 Medium | Hostname verification (SAN) on every client; one name per server cert | TC-03 |
| T-08 | Rogue device uploads using the shared password | A-19 | 4 | 4 | 16 High | Shared password removed; per-device client cert (EKU clientAuth) | TC-14, TC-15, TC-19 |
| T-09 | **Forged / edited report** accepted (happened early 2026) | A-17 | 4 | 5 | 20 Critical | PAdES signature per pathologist, timestamp, verify guide, verify page | TC-11, TC-12 |
| T-10 | Signing-key misuse or compromise | A-14 | 2 | 5 | 10 Medium | Encrypted per-person keys; revoke + notify + re-check recent reports; timestamp proves signing time | TC-12b (planned: revoked signer flagged) |
| T-11 | **AI impersonation** (cloned voice of MD, deepfake call, AI e-mail) to issue, revoke or obtain keys (suspected 2026) | A-01, A-04, A-09 | 4 | 5 | 20 Critical | Dual approval + call-back on known number for issue **and** revoke; keys non-exportable by procedure; every action alerts both IT officers | TC-13, TC-13b |
| T-12 | Issuing-CA key compromise | A-04 | 2 | 5 | 10 Medium | Encrypted key; root-only perms; name constraints limit damage; audit alert; rebuild procedure | TC-20, TC-20b |
| T-13 | Root-CA key compromise | A-01 | 1 | 5 | 5 Low | Offline, powered off, encrypted, two-person ceremony | Ceremony log review |
| T-14 | Link failure / stale CRL blocks emergency work | A-06, A-19 | 4 | 4 | 16 High | CRL checked locally on server (no network fetch); CRL expiry alert 7 days ahead; branch upload queue | TC-08 (CRL), TC-22 (planned: upload after outage) |
| T-15 | Repudiation of uploads or signatures | A-08, A-17 | 2 | 3 | 6 Low | Per-device / per-person certs; upload log with client DN | TC-14 log line |
| T-16 | Tampering with CA database or logs | A-07, A-08 | 2 | 4 | 8 Medium | Append-only logs, daily off-box copy, audit script | TC-20b |

## 3.3 Attack trees

* **Figure C1 — "Get a trusted portal certificate"**: [`diagrams/png/figC1-attack-tree-portal-cert.png`](diagrams/png/figC1-attack-tree-portal-cert.png)
* **Figure C2 — "Make a forged report look genuine"**: [`diagrams/png/figC2-attack-tree-forged-report.png`](diagrams/png/figC2-attack-tree-forged-report.png)
* **Figure C3 — AI-driven impersonation (R13)**: [`diagrams/png/figC3-attack-tree-ai-impersonation.png`](diagrams/png/figC3-attack-tree-ai-impersonation.png)

Each leaf is linked to the control that blocks it and to the test that proves it (green boxes).

## 3.4 Still to do (Weeks 3–10)

- [ ] Agree L/I scores as a group and note the reasons in the report.
- [ ] Add TC-21 (key location/permissions), TC-22 (upload after simulated outage), TC-12b (revoked signer) when Phases 4–6 are built.
- [ ] Re-rate every risk after testing (residual risk column for Section 10 of the report).
