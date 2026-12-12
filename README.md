# PulsePoint Trust: PKI and Secure Communication Lab

**CSE487 Cyber Security, Ethics and Law, Fall 2026, East West University. Mini Project, Track 2.**

PulsePoint Diagnostics is our name for the fictional diagnostic laboratory in the Track 2 brief: a central lab in Dhaka and sample-collection branches in Mirpur, Uttara and Dhanmondi. **PulsePoint Trust** is a small two-tier PKI, built and run in Docker on Ubuntu 24.04 containers, that secures:

- the **patient and doctor website** over TLS 1.3 (`https://portal.pulsepoint.test`)
- **branch uploads** over mutual TLS: every branch PC has its own certificate (`https://upload.pulsepoint.test:8443`)
- **laboratory reports** with the pathologist's PAdES digital signature, checkable by anyone

It shows, live, that the system refuses untrusted, expired and revoked certificates, old TLS versions and weak ciphers, edited reports, and a certificate request made by an AI-cloned voice.

> **Status (9 Dec 2026):** all 16 test cases pass in the Docker lab; the website, the PKI and the demonstration are complete.
> Scope: lab only. All names are under the reserved `.test` domain and every patient and result is synthetic. No fake voice or video of any real person was made; the AI threat is a written role-play.

---

## 1. Architecture

| | |
|---|---|
| ![CA hierarchy](docs/diagrams/png/fig2-ca-hierarchy.png) | ![Lab topology](docs/diagrams/png/fig3-lab-topology.png) |
| **Figure 2.** Offline Root CA R1 (ECDSA P-384, 10 years) signs only Issuing CA 1 (pathlen:0, names only under `pulsepoint.test`). Issuing CA 1 signs the servers, branch PCs and pathologists. | **Figure 3.** The Docker lab. One internal network `10.20.0.0/24` with no Internet route. The root CA container has no network at all and runs only during a ceremony. |

Other figures: data-flow diagram (Fig. 1), attack trees (Fig. C1 to C3) and the mutual-TLS upload sequence (Fig. C4) in [`docs/diagrams/`](docs/diagrams/).

| Container | Address | Role |
|---|---|---|
| `root-ca` | no network | Offline root. Started with `--profile ceremony run --rm`, only to sign the issuing CA and the root CRL |
| `issuing-ca` | 10.20.0.11 | Issues and revokes certificates (two approvers + call-back), publishes CRLs, expiry check, issuance audit |
| `lab-server` | 10.20.0.20 | nginx: website (TLS 1.3, HSTS), upload service (mutual TLS), CRL server; the web app and upload app |
| `branch-client` | 10.20.0.30 | A branch PC: own key, client certificate, attack tests |
| `pathologist` | 10.20.0.31 | Dr Farhana Rahman's workstation: her signing key never leaves it |
| `browser` | 127.0.0.1:5800 | A Firefox inside the lab (the lab root is trusted here only) |

## 2. What is where

```
pulsepoint-pki-lab/
├── pki/
│   ├── config/          root-ca.cnf, issuing-ca.cnf  (profiles, name constraints, CRL settings)
│   ├── policy/          approvers.txt, name-policy.txt
│   └── scripts/         root-ca/  issuing-ca/  device/
│                        issue.sh, revoke.sh, gencrl.sh, expiry-check.sh, audit-issuance.sh, make-csr.sh
├── docker/
│   ├── compose.yaml     the lab: containers, isolated network, volumes
│   ├── Dockerfile       one Ubuntu 24.04 image for all lab machines
│   ├── lab-server/nginx TLS, mutual TLS and CRL server configuration
│   ├── bin/             lab helpers: pp-step, pp-branch-tests, pp-sign-report, pp-verify-report ...
│   ├── setup-lab.ps1    Windows: builds the whole PKI and runs every demo step
│   └── README.md        step-by-step guide, A to Z
├── lab-server/
│   ├── webapp/          the PulsePoint website (Flask): sign-in, roles, reports, trust center, security operations
│   └── upload-app/      branch upload service behind mutual TLS
├── tests/pki-selftest.sh   28 automatic checks of the PKI scripts
├── docs/
│   ├── demo-script.md   the 10-step recorded demonstration, with what to say
│   ├── 01 … 06          system and assets, stakeholders, threat model, certificate policy, setup, authorization
│   ├── diagrams/        figures (png, svg, drawio, source)
│   └── report/          the project report and the prompt sheet
└── evidence/            where the screenshots are (see its README)
```

## 3. Run it

**You need:** Windows 10/11 with Docker Desktop (WSL 2), about 8 GB RAM, Git. First build needs Internet; the running lab has none.

> **Note:** `portal.pulsepoint.test` and the other `.test` addresses exist **only inside the lab**. They do not open from
> GitHub or from a normal browser. Start the lab (below) and open them in the lab Firefox at `http://localhost:5800`.

PowerShell, in the `docker` folder, one line at a time:

```powershell
docker compose build
docker compose up -d
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1          # Parts 1-7: CAs, keys, certificates, server, all tests
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf  # sign the sample report PP-2026-0412
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do web  # start the website with live lab data
```

`setup-lab.ps1` asks for three passphrases (Issuing CA, Root CA, Pathologist) and never stores them. Then open `http://localhost:5800` (the lab Firefox), import `/transfer/publish/root-ca.crt` under *Settings > Certificates > Authorities*, and open `https://portal.pulsepoint.test` in that lab Firefox.

Other commands:

| Command | Does |
|---|---|
| `setup-lab.ps1 -Do browser` | password-protected `.p12` files so the lab Firefox can act as each branch PC |
| `setup-lab.ps1 -Do revoke -Name branch-uttara-pc02` | live revocation with two approvers, new CRL, server reload |
| `setup-lab.ps1 -Do sign` | sign the reports the pathologist approved on the website (on her own container) |
| `setup-lab.ps1 -Do tests` | run every branch test again and show the server log |
| `setup-lab.ps1 -Reset` | delete all lab keys and certificates and start again |

## 4. The website

| Page | Who | What it shows |
|---|---|---|
| Home, About, Tests, Branches, Contact | everyone | the laboratory |
| **Check a report** | everyone, no account | search a report ID or upload a PDF: GENUINE, TAMPERED, REVOKED SIGNER, UNSIGNED or NOT TRUSTED, checked live with pyHanko against our root and CRL |
| **Trust center** | everyone | the live CA chain, fingerprints, both CRLs, downloads |
| Project report, Evidence | everyone | the report and the screenshots |
| Patient | sign-in | only their own reports |
| Doctor | sign-in | only the reports of patients they referred |
| Lab technician | sign-in | enter results; a report is a draft until signed |
| Pathologist | sign-in | approve results; then sign on her own workstation |
| Branch staff | sign-in | the branch's PC certificates, upload history, mutual-TLS log |
| **IT security (SOC)** | sign-in | certificate inventory with CRL status, expiry warnings, AI and dual-approval alerts, issuance and revocation logs, rogue-issuance audit, 16 test cases |

The sign-in page has one-click demo accounts for each role (lab only; turn off with `PP_DEMO_LOGINS=0`).

## 5. Test cases

P = positive, A = attack, D = detection. Every attack is refused with a logged reason. How to run each one live: [`docs/demo-script.md`](docs/demo-script.md).

| ID | Area | Test | Result |
|---|---|---|---|
| TC-01 | P | Portal chain, host name, TLS 1.3, HSTS | PASS |
| TC-02 | A | Fake portal with a certificate from the attacker's own CA | Refused: unable to get local issuer |
| TC-03 | A | Portal certificate presented for the wrong host name | Refused: host name mismatch |
| TC-04 | A | Certificate request with one person as both approvers | REFUSED + alert |
| TC-05 | A | Branch client certificate used as a server certificate | Refused: unsuitable purpose |
| TC-06 | A | Upload with an expired branch certificate | 403: certificate has expired |
| TC-07 | A | Upload, revoke the PC, upload again | 403: certificate revoked |
| TC-08 | D | Certificate with 4 days left; expired certificate | CRITICAL / EXPIRED alert |
| TC-09 | A | Client offers only TLS 1.0 | Refused: protocol version |
| TC-10 | A | TLS 1.2 with AES128-SHA (no forward secrecy) | Refused: handshake failure |
| TC-11 | P | Check the genuine signed report | GENUINE |
| TC-12 | A | Change NEGATIVE to POSITIVE in a copy | TAMPERED |
| TC-13 | A | AI-voice role-play: "MD" phones at 02:10, no call-back | REFUSED + alert |
| TC-14 | P | Upload from the Mirpur PC with its certificate | 201 stored |
| TC-15 | A | Upload with no certificate / attacker's certificate | 403, nothing stored |
| TC-16 | D | Certificates made outside `issue.sh` | OUT-OF-POLICY alert |

Automatic checks: `bash tests/pki-selftest.sh` (28 checks) and `docker compose exec branch-client pp-branch-tests` (all branch tests).

## 6. Security design

- **Keys:** every key is made on the machine that uses it; only CSRs leave. CA and signing keys are AES-256 encrypted. The root is offline.
- **Issuance and revocation:** two different registered approvers and a call-back on a known number, enforced by `issue.sh` and `revoke.sh`; refusals go to `alerts.log`. A phone call, email or voice note alone is never enough.
- **Limits:** issuing CA `pathlen:0` and name constraints `pulsepoint.test`; key usage per profile (serverAuth, clientAuth, document signing); server certificates 90 days.
- **TLS:** TLS 1.2 and 1.3 only, ECDHE with AEAD ciphers, HSTS, HTTP redirected to HTTPS.
- **Mutual TLS:** the upload server checks the chain, expiry and the CRL before the request reaches the app; every refusal is logged with its reason.
- **Revocation and monitoring:** CRLs every 7 days and at once after a revocation; expiry warnings at 30/14/7 days (CRLs 4/2 days); a daily issuance audit.
- **Website:** salted password hashes, lockout after 5 failures, Secure/HttpOnly/SameSite=Strict session, CSRF tokens, CSP, role-based access, audit log; public report checks show initials only.

## 7. Rules

- **Never commit, paste, screenshot or share a private key or passphrase**, including with AI tools. `.gitignore` blocks `*.key`, `*.p12`, `private/` and passphrase files; all CA data lives in Docker volumes, not in this repository.
- Install the lab root certificate **only in the lab Firefox**, never in your own browser.
- Test only this lab. Never scan university, third-party or public systems.

## 8. Stop and clean up

```powershell
docker compose --profile ceremony down          # stops the lab, KEEPS keys and certificates
docker compose --profile ceremony down -v       # END OF SEMESTER ONLY: destroys every CA key and certificate
```
At the end of the semester we destroy the lab CA keys with the second command and state it in the report.

## 9. Team

CSE487 Cyber Security, Ethics and Law, Fall 2026, East West University. Mini Project Track 2: PKI and Secure Communication.
Submitted to Muhammed Yaseen Morshed Adib, Lecturer, Department of CSE.

| Member | ID | Role |
|---|---|---|
| Anisha Anjum | 2023-1-60-103 | Docker lab, two-tier PKI (root and issuing CA, issue/revoke scripts), nginx TLS and mutual TLS, PulsePoint web portal, demonstration video |
| Nabiha Binte Nasher | 2023-1-60-176 | Threat model (assets, stakeholders, STRIDE, attack trees), legal and ethical analysis, report |
| Sheikh Faiaz Ahmed Arnob | 2023-3-60-234 | Testing, evidence, certificate policy review, presentation |
