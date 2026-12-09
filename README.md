# PulsePoint Trust — PKI & Secure Communication for PulsePoint Diagnostics

**CSE487 Cyber Security, Ethics and Law · Fall 2026 · East West University · Mini Project, Track 2**

PulsePoint Diagnostics is our name for the fictional diagnostic laboratory in the Track 2 brief (central lab in Dhaka, branches in Mirpur, Uttara and Dhanmondi). **PulsePoint Trust** is a small two-tier PKI that secures the patient portal (TLS), the branch uploads (mutual TLS) and the laboratory reports (digital signatures), and shows that it stops wrongly issued certificates, expired or revoked certificates, and protocol downgrade.

All data is synthetic and every name is under the reserved `.test` domain. **Submission: 12 December 2026.**

## Team

| Member | GitHub | Owns |
|---|---|---|
| [Member 1] | @[username] | PKI: CAs, certificate policy, issue/revoke scripts, key management |
| [Member 2] | @[username] | Lab VMs, nginx TLS + mutual TLS, downgrade tests |
| [Member 3] | @[username] | Portal (HTML/CSS), PDF report signing, doctor guide |
| [Member 4] | @[username] | Threat model, law, ethics, evidence, demo video, report editing |

## What is where

```
pulsepoint-pki-lab/
├── docs/
│   ├── report/        PulsePoint report (.docx, course template) + Prompt Sheet
│   ├── diagrams/      Figure 1–3, C1–C4: png/ svg/ drawio/ src/  + viva guide (README)
│   ├── 01-system-and-assets.md … 06-authorization-statement.md   design notes behind the report
│   └── templates/     build log, test table (A7), learning log (A9)
├── pki/
│   ├── config/        root-ca.cnf, issuing-ca.cnf (profiles, name constraints)
│   ├── policy/        approvers.txt, name-policy.txt
│   ├── scripts/       root-ca/  issuing-ca/  device/   (issue, revoke, CRL, expiry, audit)
│   └── requests/examples/   request forms, incl. the AI role-play attack
├── docker/            compose.yaml, Dockerfile, nginx configs, pp-* helper commands, A–Z guide (README)
├── lab-server/        portal/ (HTML/CSS) + upload-app/ (Flask, behind nginx)
├── tests/pki-selftest.sh   28 automated PKI/TLS checks
└── evidence/          E-xx screenshots + register (fill during lab tests)
```

## Quick start

```bash
git clone https://github.com/Anisha-Anjum/pulsepoint-pki-lab.git
cd pulsepoint-pki-lab
./tests/pki-selftest.sh            # builds a throw-away PKI in /tmp → "PASS: 28   FAIL: 0"
```

* **See the portal:** open `lab-server/portal/index.html` in any browser.
* **Build the lab (Docker):** follow [`docker/README.md`](docker/README.md), Parts 0–10, A to Z.
* **Explain the diagrams:** [`docs/diagrams/README.md`](docs/diagrams/README.md).

## Every member: your first commit (5 minutes)

1. Accept the collaborator invitation (GitHub e-mail or <https://github.com/notifications>).
2. Clone the repo (command above) or use GitHub Desktop → *Clone repository*.
3. Put your name and GitHub username in the **Team** table above.
4. Commit and push **from your own account**:
   ```bash
   git add README.md
   git commit -m "Add <your name> to team table"
   git pull --rebase     # get the others' changes first
   git push
   ```
5. Check that your commit shows under *Commits* with your name. The commit history is part of the contribution evidence (peer assessment).

## Status (6 Dec 2026)

| Part | Status |
|---|---|
| Report Sections 1–9, references, appendices | ✅ draft in `docs/report/`; fill the yellow parts |
| Diagrams (Figure 1–3, C1–C4) | ✅ final, editable in draw.io |
| PKI scripts + self-test | ✅ 28/28 pass |
| Patient portal (HTML/CSS) | ✅ ready to copy to lab-server |
| Docker lab: nginx, mutual TLS, revocation, PDF signing | ✅ files tested (nginx, upload app, pyHanko); ⬜ run on your PC (docker/README.md) |
| Run TC-01…TC-16, screenshots (Appendix B) | ⬜ to do |
| Demo video (7–8 min), slides | ⬜ to do |

## Rules — read before your first commit

* **Never commit a private key**, passphrase, `.p12` or CA database. `.gitignore` blocks the usual names; still check `git status` before every commit.
* The lab root certificate goes only into the branch-client VM, never your own browser.
* Synthetic data only. No fake voice/video of real people.
* Add every AI prompt you use to the Prompt Sheet (`docs/report/`).
