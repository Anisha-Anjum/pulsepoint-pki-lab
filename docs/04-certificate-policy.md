# PulsePoint Trust Certificate Policy — v0.1 (DRAFT) · R4

**Organisation:** PulsePoint Diagnostics Ltd. (fictional) · **Scope:** lab namespace `pulsepoint.test` only · **Owner:** IT officer 1 · **Review:** every 12 months or after any incident. *(Limit: 3 pages.)*

## 1. Hierarchy

Two tiers (Figure 2). **Root CA R1** is offline: its VM stays powered off with no network, and is started only for a two-person ceremony to sign an issuing-CA certificate or re-sign the root CRL. **Issuing CA 1** is online and issues all leaf certificates. *Why:* if the online CA is compromised, the root can revoke it and sign a new one without every client re-installing a trust anchor.

## 2. Algorithms and key sizes

| Item | Choice | Reason |
|---|---|---|
| CA keys | ECDSA P-384, SHA-384 | ~192-bit strength for long-lived keys (NIST SP 800-57); small, fast |
| Leaf keys | ECDSA P-256, SHA-256 (RSA ≥ 3072 accepted) | 128-bit strength matching the 90-day–1-year lifetime; supported by browsers, nginx, PDF readers |
| Refused | RSA < 3072, SHA-1, MD5, other curves | `issue.sh` rejects them (TC-04d) |
| Key encryption | AES-256 for CA and signing keys | Theft of the file alone is not enough |
| TLS | TLS 1.3 preferred; TLS 1.2 only with ECDHE + AES-GCM/ChaCha20; ≤ TLS 1.1 off | Forward secrecy + AEAD (NIST SP 800-52 Rev. 2, Mozilla "intermediate") |

## 3. Certificate types (profiles)

| Profile | Subject / SAN | Key Usage | Extended Key Usage | Validity | Allowed use |
|---|---|---|---|---|---|
| Root CA | CN=PulsePoint Root CA R1 | keyCertSign, cRLSign | — | 10 years | Sign issuing CAs and the root CRL |
| Issuing CA | CN=PulsePoint Issuing CA 1; **pathlen:0**; **name constraints `pulsepoint.test`** | keyCertSign, cRLSign | — | 5 years | Sign leaf certs and the issuing CRL |
| TLS server | DNS: `portal`/`upload`/`crl.pulsepoint.test` | digitalSignature | serverAuth | **90 days** | Server side of TLS only |
| Branch client | DNS: `branch-<site>-pcNN.pulsepoint.test` | digitalSignature | clientAuth | **365 days** | Client side of mutual TLS only |
| Document signer | email: `<name>@pulsepoint.test`, CN = pathologist name | digitalSignature, nonRepudiation | emailProtection, MS doc-signing, id-kp-documentSigning | **365 days** | Signing PDF reports only |

**Key usage limits matter:** a branch certificate cannot act as a server (TC-05) and a server certificate cannot log in as a branch (TC-19). Subject and SAN are written by the CA from the approved request; anything a CSR asks for is ignored (`copy_extensions = none`).

**One signing key per pathologist** (not one organisation key): each report shows *who* approved it, a leaked key affects one person's reports only, and pathologists can trust that nobody else signs as them. The cost (12 certificates) is handled by the expiry script.

## 4. Who approves issuance

| Profile | Requester | Approvals (two different people, neither the requester) |
|---|---|---|
| TLS server | IT officer | ≥ 1 IT officer + second registered approver |
| Branch client | IT officer (on branch manager's request) | ≥ 1 IT officer + second registered approver |
| Document signer | IT officer | **Lab director** + one other registered approver |
| Issuing CA | IT officer 1 | Root ceremony: IT officer + MD present |

Every approval is confirmed by **calling the approver back on the number in `policy/approvers.txt`** — never a number given in the request, e-mail or call. Voice and video alone are not accepted as proof of identity (AI-driven threat).

## 5. Key generation and protection

Keys are created on the device that uses them (`make-csr.sh`); only the CSR travels. No private key is ever sent by e-mail, chat, USB to a third party, shared drive, git or an AI tool. CA keys: root-readable only, encrypted, backed up encrypted. Full lifecycle in the Key Management Plan (R9, Phase 6).

## 6. Revocation

* **Who:** same two-approver rule as issuance (an attacker must not be able to switch off the portal with one phone call). `revoke.sh` enforces it.
* **Reasons:** keyCompromise, superseded, cessationOfOperation, affiliationChanged.
* **Publication:** CRLs only (lab scale; OCSP stapling is extension X6). Issuing CRL valid **7 days**, re-issued **daily** and immediately after every revocation. Root CRL valid 365 days.
* **Stated time:** a revoked certificate is rejected by the upload service **within 1 hour** of approval (revoke → CRL → copy → `nginx -s reload`, ~2 minutes in the lab). TC-07, TC-18.

## 7. Renewal and expiry warnings

`expiry-check.sh` runs daily for all valid certificates (NOTICE ≤ 30 days, WARNING ≤ 14, CRITICAL ≤ 7) **and both CRLs** (WARNING ≤ 4 days, i.e. no new CRL for 3 days; CRITICAL ≤ 2), alerting both IT officers. Renewal uses a **new key pair** and a new request ID. Server certificates are renewed at ~60 days of their 90.

## 8. If revocation status cannot be reached (decision D-02)

The upload server holds the CRLs **locally**, so a branch-link failure never stops revocation checking. If a CRL has expired (issuing CA down > 7 days), the server **fails closed** for uploads (rejects), because accepting a possibly-stolen branch certificate would let forged sample data into medical records. Availability is protected instead by the 7-day margin, the WARNING after 3 days without a new CRL, and the branch upload queue. Emergency reports are served by the portal, which does not depend on client-certificate revocation. Full trade-off in A4 (D-02).

## 9. Records

Issuance, revocation and alert logs are append-only (`chattr +a`), copied daily to the lab-server, kept for the retention period set in the legal analysis.
