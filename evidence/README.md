# Evidence

The screenshots are numbered as in the project report (Appendix B) and shown on the website's **Evidence** page
(`https://portal.pulsepoint.test/evidence`). The image files are in
[`lab-server/webapp/static/evidence/`](../lab-server/webapp/static/evidence/).

**Never** include private keys, passphrases or real personal data in a screenshot. Passphrases are typed hidden.

| ID | Test | What it shows |
|---|---|---|
| E-01 | isolation | `ping 8.8.8.8` fails, `portal.pulsepoint.test` answers, no `root-ca` container running |
| E-02 | ceremony | root container has only `lo`; issuing CA: `CA:TRUE, pathlen:0`, name constraints `pulsepoint.test` |
| E-02b | issuance | each machine makes its own key; every request has two approvers and a call-back |
| E-03 | TC-01 | warning before the root is trusted; chain portal -> Issuing CA 1 -> Root CA R1; TLS 1.3 |
| E-04 | TC-02, 03, 05, 09, 10 | attacker's CA, wrong host name, wrong key usage, TLS 1.0 and weak cipher refused |
| E-06 | TC-04, TC-13 | single approver and AI-voice request refused, both in `alerts.log` |
| E-08 | TC-06, 14, 15 | valid upload stored; no, untrusted and expired certificates refused with the reason |
| E-09 | TC-07 | live revocation: accepted, revoked with two approvers, refused |
| E-10 | TC-08, TC-16 | EXPIRED / CRITICAL warnings; OUT-OF-POLICY certificates found by the audit |
| E-13 / E-14 | TC-11, TC-12 | genuine report GENUINE; edited copy TAMPERED |
| E-19 / E-20 | browser | branch PC certificates in the lab browser; upload page refusing a browser without one |

Live evidence: the website's *Check a report*, *Trust center* and *Security operations* pages read the real lab state.
