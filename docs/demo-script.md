# Demonstration script (spec §11.2, 5–8 minutes)

Shown in the order the brief asks for. Each step is labelled with its test ID. Nothing is staged: every result comes
from the running Docker lab. Never show a private key or a passphrase (they are typed hidden).

Run the PowerShell commands in the `docker` folder. "Lab Firefox" means `http://localhost:5800`.

---

## 1. The lab and how it is isolated

```powershell
docker compose ps
docker compose exec branch-client ping -c 2 8.8.8.8
docker compose exec branch-client ping -c 2 portal.pulsepoint.test
```
**Shows:** five containers, no `root-ca`; the Internet is unreachable; the lab server answers.
**Say:** the lab network is `internal: true`, so no container can reach the Internet and nothing outside can reach in.

## 2. The certificate chain, with the root CA offline

```powershell
docker compose --profile ceremony run --rm root-ca ip -brief addr
docker compose exec lab-server openssl verify -CAfile /transfer/publish/root-ca.crt -untrusted /transfer/publish/issuing-ca.crt /transfer/publish/issued/portal.pulsepoint.test.crt
docker compose exec issuing-ca openssl x509 -in /opt/pulsepoint/issuing-ca/issuing-ca.crt -noout -issuer -ext basicConstraints,nameConstraints
```
Website: **Trust center**.
**Shows:** the root container has only `lo`; the chain verifies `OK`; the issuing CA has `pathlen:0` and may only name `pulsepoint.test`.
**Say:** the root key is encrypted, has no network and signs only the issuing CA in a recorded ceremony. A stolen issuing CA still cannot make a CA or a certificate for another domain.

## 3. The portal over HTTPS, chain and protocol version (TC-01)

Lab Firefox: open `http://portal.pulsepoint.test` (it moves to HTTPS), then the site icon > *Connection secure* > *More information* > *View Certificate*.
```powershell
docker compose exec branch-client pp-branch-tests TC-01
```
**Shows:** TLS 1.3, TLS_AES_256_GCM_SHA384, the three-level chain, HSTS and the 301 redirect.
**Say:** chain validation checks each signature up to our root; ECDHE gives forward secrecy; HSTS stops SSL stripping.

## 4. Old version and weak suite refused (TC-09, TC-10)

```powershell
docker compose exec branch-client pp-branch-tests TC-09
docker compose exec branch-client pp-branch-tests TC-10
docker compose exec branch-client testssl --quiet -p portal.pulsepoint.test
```
Optional: `TC-02` (attacker's CA), `TC-03` (wrong host name), `TC-05` (key-usage limit).
**Shows:** TLS 1.0 refused with *protocol version*; AES128-SHA refused with *handshake failure*; testssl: only TLS 1.2 and 1.3 offered.

## 5. Branch uploads: valid accepted; untrusted, expired and revoked refused and logged (TC-14, TC-15, TC-06)

Lab Firefox has the branch PC certificates (`setup-lab.ps1 -Do browser`, then *Your Certificates > Import*).
Between two PCs run `docker compose restart browser` and reload, because a browser remembers its certificate choice for the session.

1. `https://upload.pulsepoint.test:8443/upload`, choose **branch-mirpur-pc01**: *This PC is recognised*; upload `specimen-form.txt`: *Form received* (TC-14).
2. Choose *Don't send a certificate*: *Upload refused, no certificate* (TC-15).
3. Choose **branch-dhanmondi-pc01**: *certificate has expired* (TC-06).
4. `docker compose exec branch-client pp-branch-tests TC-15`: attacker's certificate refused (TC-15b).
5. Website, sign in as **Branch staff** and **IT security**: the mutual-TLS log shows each attempt and its reason.

**Say:** the server checks chain, expiry and CRL during the TLS handshake, before the app sees the request; refused requests never reach the code.

## 6. A certificate revoked, then rejected (TC-07)

1. Lab Firefox: upload page with **branch-uttara-pc02**: recognised.
2. `powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke -Name branch-uttara-pc02` (Issuing CA passphrase).
3. `docker compose restart browser`, reload, choose **branch-uttara-pc02**: *certificate revoked*.
4. Website, IT security: the PC is REVOKED and listed under Revocations.

**Say:** revocation also needs two approvers; the new CRL is loaded without restarting the server.

## 7. An expiry warning (TC-08, and TC-16)

```powershell
docker compose exec issuing-ca expiry-check.sh
docker compose exec issuing-ca audit-issuance.sh
```
Website, IT security: *Expiry* and *Rogue-issuance audit*.
**Shows:** EXPIRED and CRITICAL (4 days) alerts; two OUT-OF-POLICY certificates.
**Say:** certificates warn at 30/14/7 days and CRLs at 4/2 days; the audit compares every certificate with the approved issuance log.

## 8. A genuine signed report verifying, and an edited copy failing (TC-11, TC-12)

1. Website, **Lab technician**: enter a Dengue NS1 result: draft report, *Waiting for pathologist*.
2. **Pathologist**: *Approve*.
3. `powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do sign` (Pathologist passphrase): signed on her container.
4. **Check a report**: search the ID: *This report is genuine* (TC-11).
5. Upload `/config/pulsepoint/report-edited.pdf`: *This copy was changed after signing* (TC-12).

**Say:** the signing key never reaches the web server; the check verifies the chain to our root, the CRL, the key usage and the document hash.

## 9. The AI-driven threat test (TC-13, TC-04)

```powershell
docker compose exec issuing-ca pp-step attack-ai
```
Website, IT security: *AI / dual approval* and *Issuance log*.
**Shows:** the request "from the MD" with no call-back is REFUSED; one person as both approvers is REFUSED; both are alerts.
**Say:** we trust the process, not the voice: two different approvers and a call-back on a known number, enforced in code.

## 10. The remaining risks (30 seconds)

1. The issuing CA is online; in production its key would be in an HSM.
2. Clients that cache an old CRL may accept a revoked certificate for a while; OCSP stapling or shorter certificates reduce this.
3. The call-back rule depends on people; training and audits are needed.
4. ECDSA will need to move to post-quantum signatures; our algorithms are configuration, so certificates can be re-issued.

All data is synthetic, and the CA keys are destroyed at the end of the semester (`docker compose --profile ceremony down -v`).
