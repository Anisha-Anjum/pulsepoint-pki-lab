# 2. Stakeholders (R2 · Template A2)

## 2.1 Stakeholder register

| # | Stakeholder | Needs | Conflicts with | How the design handles it |
|---|---|---|---|---|
| S1 | Patients (~40,000) | Easy phone access, private results, genuine reports | IT security (extra steps) | Real certificate chain → no browser warning; nothing for patients to install; HTTPS + HSTS automatic |
| S2 | Referring doctors (~300) | Fast reports; a simple way to check a forwarded report | Verification steps slow them down | Signature visible in a normal PDF reader; one-page guide; verify page by report ID/QR; doctors need no certificate |
| S3 | Pathologists (12) | Quick signing; confidence their signature cannot be misused | Management (cost/simplicity of one org key) | One key per pathologist (accountability); passphrase once per signing session, batch signing |
| S4 | Branch and front-desk staff | Uploads that just work; clear error messages | Mutual TLS can silently block uploads | Expiry warnings to IT 30/14/7 days ahead; plain-language error page ("this PC's certificate expired — call IT, use queue"); local queue during outages |
| S5 | IT officers (2) | Something they can run, renew and fix at 2 a.m. | Strong controls add procedures | Scripted issue/revoke/renew; one request form; runbook; self-test (`tests/pki-selftest.sh`) |
| S6 | Management / MD | Low cost, no outages, protected reputation | Dual approval takes their time; wants traffic inspection (ethics dilemma) | Open-source tools; outage prevention via expiry checks; approval by phone call-back takes < 2 min |
| S7 | Employers and corporate clients | Reliable report verification; assurance about data security | Patients' privacy (want more data than needed) | Verify authenticity without seeing more than the report; NID masked |
| S8 | Regulators and law enforcement | Legal compliance; evidence that stands up | Patient privacy; encryption | Signed, timestamped reports + append-only logs as evidence; lawful-request procedure (legal section) |
| S9 | Licensed certifying authority (CCA-licensed CA) | Sells certificates for legally recognised digital signatures | Budget | Decision recorded: private CA for internal use; licensed certificates only where the law requires (legal section) |
| S10 | Patients' families / emergency clinicians | Emergency reports within 1 hour, 24/7 | Fail-closed security during link failures | CRL kept locally on the server; branch queue; emergency procedure (cert policy §8) |

## 2.2 Main conflicts (≥3 required)

| ID | Conflict | Trade-off we chose | Linked decision / test |
|---|---|---|---|
| C-1 | **Security vs availability** — strict revocation checking (fail-closed) vs emergency reports within 1 hour when links fail | Server checks a *local* CRL valid 7 days, renewed daily → link failure does not stop checking; if the CRL itself is stale we fail closed and IT gets a CRITICAL alert 7 days ahead | D-02, TC-07, TC-08 |
| C-2 | **Accountability vs simplicity** — per-pathologist signing keys vs one organisation key | Per-pathologist keys (non-repudiation, smaller blast radius when one key leaks); cost = 12 certificates to renew, handled by expiry script | D-03, TC-11, TC-12 |
| C-3 | **Speed vs impersonation defence** — MD wants instant action by phone vs dual approval and call-back | Two approvers + call-back on known number for every issuance and revocation; emergency path uses pre-issued spare branch certificates instead of skipping approval | D-04, TC-13, TC-13b |
| C-4 | **Legacy compatibility vs downgrade protection** — the old branch PC needs TLS 1.0 | Do not weaken any server; isolate the old PC behind a branch relay that speaks TLS 1.3 + mTLS until the PC is replaced | D-01, TC-09, TC-10 |
| C-5 | **Management's wish to inspect traffic vs staff privacy** | Analysed as the ethical dilemma (Section 12) | R15 |
