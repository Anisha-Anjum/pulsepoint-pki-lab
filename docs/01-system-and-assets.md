# 1. System, diagrams and assets (R1 · Template A1)

> PulsePoint Diagnostics Ltd. is fictional. All names, numbers and patient data in this project are synthetic. All lab names use the reserved `.test` domain.

## 1.1 The organisation

PulsePoint Diagnostics runs a central laboratory in Dhaka and three sample-collection branches (Mirpur, Uttara, Dhanmondi). It has about 140 staff (12 pathologists, ~70 technicians, 2 IT officers) and processes ~1,200 samples a day for walk-in patients, ~300 referring doctors and corporate clients (job and visa medical checks).

| Part of the system | Users | Holds / does |
|---|---|---|
| Patient portal (web) | ~40,000 patients | Test results (health data), phone numbers, NID for some corporate clients; PDF download |
| Doctor portal (web) | Referring doctors | Their patients' reports (often forwarded by messaging apps) |
| Branch upload service | Branch PCs | Sample registrations and scanned forms over unreliable broadband |
| Laboratory system + report server | Technicians, pathologists | All results; produces PDF reports after pathologist approval |
| Remote administration | 2 IT officers | Server settings and credentials |

## 1.2 What is wrong today → what PulsePoint Trust changes

| Problem today | Our control | Requirement | Test |
|---|---|---|---|
| Branch uploads over plain HTTP with one shared password | Per-device client certificates, mutual TLS 1.3 | R6 | TC-14…TC-19 |
| Self-signed portal cert; staff tell patients to click through | Two-tier private CA, full chain, HSTS | R4, R5 | TC-01…TC-03 |
| Portal private key on a shared network drive | Key generated on the server, never copied; key plan | R9 | TC-21 (planned) |
| TLS 1.0 and weak ciphers enabled for one old PC | TLS 1.3 (+1.2 AEAD/ECDHE only); old PC isolated behind a relay | R5 | TC-09, TC-10 |
| PDF reports carry a scanned signature image | Per-pathologist PAdES digital signatures + timestamp | R8 | TC-11, TC-12 |
| Nobody tracks expiry or revocation | Expiry warnings, CRL, issuance log + audit | R7 | TC-06…TC-08, TC-20b |

## 1.3 Diagrams

| Figure | Diagram | File |
|---|---|---|
| Figure 1 | Real system: data flows F1–F13 and trust boundaries TB-1…TB-6 | [`diagrams/png/fig1-dfd.png`](diagrams/png/fig1-dfd.png) |
| Figure 2 | PKI hierarchy and certificate profiles | [`diagrams/png/fig2-ca-hierarchy.png`](diagrams/png/fig2-ca-hierarchy.png) |
| Figure 3 | Lab copy (VirtualBox topology) | [`diagrams/png/fig3-lab-topology.png`](diagrams/png/fig3-lab-topology.png) |
| Figure C1–C3 | Attack trees (see threat model) | `diagrams/png/figC1…figC3` |
| Figure C4 | Mutual-TLS upload sequence | [`diagrams/png/figC4-mtls-upload.png`](diagrams/png/figC4-mtls-upload.png) |

Editable draw.io files are in [`diagrams/drawio/`](diagrams/drawio); see [`diagrams/README.md`](diagrams/README.md) for how to edit them and how to explain each figure in the viva.

### Trust boundaries

| ID | Boundary | What crosses it |
|---|---|---|
| TB-1 | Internet ↔ DMZ | Patients' and doctors' HTTPS sessions |
| TB-2 | Branch sites ↔ DMZ | Sample uploads over broadband |
| TB-3 | DMZ ↔ core lab network | Portal/upload apps talking to the lab system |
| TB-4 | Core network ↔ signing | Approved results going to pathologist signing |
| TB-5 | PKI ↔ everything | CSRs in; certificates and CRLs out; root ceremony |
| (TB-6) | Human operators ↔ systems | Requests and approvals by IT officers, MD, lab director — the boundary the AI-impersonation attack targets |

### Real system vs lab copy

| Real system | Lab copy | Difference to state in the report |
|---|---|---|
| Physical servers, public DNS name | VMs, `*.pulsepoint.test` in `/etc/hosts` | A public portal would need a certificate from a publicly trusted CA (browsers do not trust our private root); our private CA stays for internal/branch/signing use |
| Root key in a safe / HSM | Encrypted key file on a powered-off VM, backup on 2 USB sticks | No HSM in budget; TPM/token is extension X2 |
| 3 branches, many PCs | 1 branch-client VM playing every branch | Branch identity comes from the certificate, not the VM |
| Real patients | Synthetic patients (e.g. `P-1001 Test Patient`) | No real personal data anywhere |

## 1.4 Asset inventory (A1)

C/I/A = confidentiality / integrity / availability need (H/M/L).

| ID | Asset | Type | Location (lab) | Owner | C / I / A | Protection |
|---|---|---|---|---|---|---|
| A-01 | Root CA private key | Key | root-ca VM, `/opt/pulsepoint/root-ca/private/` (AES-256) + 2 encrypted USB backups | IT officer 1 + MD (two-person) | H / H / L | Offline VM, passphrase split knowledge, ceremony log |
| A-02 | Root CA certificate | Certificate | Every lab client trust store, website (fingerprint) | IT officer 1 | L / H / H | Fingerprint published and read out at install |
| A-03 | Root CRL | Revocation data | lab-server `/etc/nginx/pki/`, `crl.pulsepoint.test` | IT officer 1 | L / H / M | Signed by root; renewed yearly at ceremony |
| A-04 | Issuing CA private key | Key | issuing-ca VM (AES-256 encrypted file) | IT officer 1 | H / H / M | Passphrase; root-only perms; name constraints; audit (X4); token (X2) |
| A-05 | Issuing CA certificate | Certificate | lab-server chain file, clients | IT officer 1 | L / H / H | Served in full chain |
| A-06 | Issuing CRL | Revocation data | lab-server, `crl.pulsepoint.test` | IT officer 2 | L / H / H | Signed; 7-day validity; daily cron; expiry check |
| A-07 | CA database (`index.txt`, serials) | Record | issuing-ca VM | IT officer 1 | M / H / M | Root perms; backup; audit compares with issuance log |
| A-08 | Issuance / revocation / alert logs | Log | issuing-ca `/opt/pulsepoint/logs/` | IT officer 2 | M / H / M | Append-only (`chattr +a`), copied to lab-server daily |
| A-09 | Portal TLS private key | Key | lab-server `/etc/nginx/pki/private/` | IT officer 1 | H / H / H | Generated on server, mode 600, never copied (was on shared drive) |
| A-10 | Portal TLS certificate | Certificate | lab-server | IT officer 1 | L / H / H | 90-day, expiry warning |
| A-11 | Upload-service TLS key + cert | Key + cert | lab-server | IT officer 1 | H / H / H | As A-09/A-10 |
| A-12 | Branch device keys (one per PC) | Key | each branch PC (branch-client VM) | Branch manager | H / H / H | Generated on device, mode 600; revoked if PC lost |
| A-13 | Branch device certificates | Certificate | branch PCs, CA db | IT officer 2 | L / H / H | 365-day, expiry warning |
| A-14 | Pathologist signing keys (×12) | Key | pathologist workstations (encrypted) | Each pathologist | H / H / M | Passphrase per signing session, revoke + notify on loss |
| A-15 | Pathologist signing certificates | Certificate | in every signed PDF | Lab director | L / H / M | 365-day; revocation published |
| A-16 | Patient test results | Health data | lab system DB | Lab director | H / H / H | TLS in transit, access control, retention policy |
| A-17 | Signed PDF reports | Document | report server, patients, doctors, employers | Pathologist | H / H / H | PAdES signature, verify guide |
| A-18 | NID numbers (corporate clients) | Personal data | lab system DB | Lab director | H / M / M | Minimise, mask in logs and UI |
| A-19 | Uploaded registrations / scanned forms | Personal + health data | lab-server upload store | Branch manager | H / H / H | Accepted only over mTLS; nothing stored on rejection |
| A-20 | Certificate policy + approver register | Policy | git repo `pki/policy/` | IT officer 1 | L / H / M | Changes by reviewed pull request only |
| A-21 | Admin credentials (SSH) | Credential | IT officers | IT officers | H / H / M | SSH keys (short-lived SSH certs = X5) |
| A-22 | nginx / app configuration | Configuration | lab-server | IT officer 2 | M / H / H | In git, secrets removed |

22 assets (≥15 required), 15 of them keys, certificates or revocation data.
