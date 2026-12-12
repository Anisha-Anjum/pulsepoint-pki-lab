# PulsePoint lab in Docker: A to Z guide

Follow this guide from top to bottom once and the whole lab is built, and every test in the report
(TC-01 to TC-16) has been run. Each step says **where to type the command**, **what you should see**
and **which screenshot (E-xx) to take**.

> Every command and its expected output has been tested: the PKI scripts, nginx configs, upload app and
> PDF signing were run against real nginx. Only the Docker image build happens for the first time on your PC.

---

## Quick way: everything with one script (setup-lab.ps1)

Open PowerShell in the `docker` folder:
```powershell
docker compose build
docker compose up -d
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1
```
It asks for three passphrases first (Issuing CA, Root CA, Pathologist), each twice. Parts 1 to 7 then run
by themselves, pausing after each part so you can take the screenshot (E-xx). After that:
```powershell
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke   # Part 8: live revocation (TC-07)
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf      # Part 9: signed report (TC-11, TC-12)
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do tests    # run every test again
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Reset       # delete everything and set up again
```
For the browser demo (video), run `-Do browser`. It makes a second Uttara PC (PC 02), creates a
password-protected `.p12` file for each branch PC and puts them in `/config/pulsepoint` inside the lab
Firefox. Then import them in Firefox (*Your Certificates > Import*), open
`https://upload.pulsepoint.test:8443/upload`, and upload a PDF on the portal's *Check a report* page.

Part 6 (padlock in the lab Firefox) is done by hand, see below. The parts below explain each step, so you
can say in the viva what every command does. The script runs exactly these steps (`docker/bin/pp-step`).

---

## PulsePoint website (for the demo)

```powershell
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf    # once: signs PP-2026-0412 and publishes it on the portal
powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do web    # starts the website with the real lab data
```
Then open `https://portal.pulsepoint.test` in the lab Firefox (`http://localhost:5800`) > **Sign in** >
one-click button for each role. When the pathologist **approves** a report, sign it with
`setup-lab.ps1 -Do sign` (the signing key exists only in the pathologist container).

---

## What is in the lab (Figure 3)

| Container | Job | Network |
|---|---|---|
| `root-ca` | Offline Root CA. Runs only during the ceremony, then is removed. | **no network** (`network_mode: none`) |
| `issuing-ca` | Issues and revokes certificates, publishes the CRL | lab (10.20.0.11) |
| `lab-server` | nginx: portal (443), upload with mTLS (8443), CRL (80), upload app, website | lab (10.20.0.20) |
| `branch-client` | Branch PC: uploads, attack tests, an old PC | lab (10.20.0.30) |
| `pathologist` | Pathologist workstation: signs PDF reports | lab (10.20.0.31) |
| `browser` | Firefox inside the lab. The root certificate never goes into your own Windows browser. | lab + `localhost:5800` for the screen only |

* **lab network = `internal: true`**: there is no route to the internet.
* **`usb` volume (`/transfer`)** works like a USB stick. CSRs, certificates and CRLs move between containers
  through it. **Private keys never go to `/transfer`.**
* Each container keeps its keys in its own volume.

---

## Part 0: preparation (once, 20 to 40 minutes)

1. Install **Docker Desktop** (Windows: WSL 2 backend). Start it and wait until "Engine running" shows at the bottom left.
2. Put the project folder in a path **without spaces**, for example `C:\cse487\pulsepoint-pki-lab`.
3. In **PowerShell**:
   ```powershell
   cd C:\cse487\pulsepoint-pki-lab\docker
   docker version
   ```
   If both Client and Server versions show, Docker is ready.

> From here on, run **every `docker compose ...` command from this `docker` folder.**

---

## Part 1: build the image and start the lab (10 to 20 minutes, needs internet the first time)

```powershell
docker compose build
docker compose up -d
docker compose ps
```
**Expected:** `issuing-ca`, `lab-server`, `branch-client`, `pathologist`, `browser` all *running*.
`root-ca` is **not** in the list, because it runs only during the ceremony.

**Isolation test (E-01):**
```powershell
docker compose exec branch-client ping -c 2 -W 2 8.8.8.8
docker compose exec branch-client ping -c 2 portal.pulsepoint.test
```
The first one **fails** (no internet), the second one **replies** (the lab network works).
**E-01:** both ping outputs and `docker compose ps` together.

---

## Part 2: two-tier CA and the ceremony (15 minutes)

Type passphrases yourself when asked (they are hidden). **Write them down; if you forget one you must start again.**
Use different passphrases for the Root CA and the Issuing CA.

> **Inside a container, paste one line at a time, then press Enter.** Pasting several lines at once sends the
> later lines into the passphrase prompt. A passphrase must be at least 4 characters and typed the same twice.
> If not, the script says `key NOT created`; just run the script again.

### 2a. Issuing CA key and CSR
```powershell
docker compose exec issuing-ca bash
```
Inside the container (`root@issuing-ca:~#`):
```bash
02-issuing-csr.sh
mkdir -p /transfer/csr && cp /opt/pulsepoint/issuing-ca/csr/issuing-ca.csr /transfer/csr/
exit
```

### 2b. Root CA ceremony (offline container)
```powershell
docker compose --profile ceremony run --rm root-ca bash
```
Inside (`root@root-ca:~#`):
```bash
ip addr                       # shows only "lo": no network            -> E-02 (first part)
01-root-init.sh               # root key + 10-year root certificate
03-root-sign-issuing.sh /transfer/csr/issuing-ca.csr     # compare the hash, then type "yes"
mkdir -p /transfer/root-out
cp /opt/pulsepoint/root-ca/certs/issuing-ca.crt /opt/pulsepoint/root-ca/root-ca.crt \
   /opt/pulsepoint/root-ca/crl/root-ca.crl /transfer/root-out/
exit                          # the container is removed = the root is "switched off"
```
Ceremony rule: two members are present. One reads aloud the CSR hash shown at the end of 2a, the other
checks it in 2b. Record it in the build log.

### 2c. Install the Issuing CA
```powershell
docker compose exec issuing-ca bash
```
```bash
04-issuing-install.sh /transfer/root-out/issuing-ca.crt /transfer/root-out/root-ca.crt /transfer/root-out/root-ca.crl
openssl x509 -in /opt/pulsepoint/issuing-ca/issuing-ca.crt -noout -text | grep -A2 -E "Basic Constraints|Name Constraints"
exit
```
**E-02:** `CA:TRUE, pathlen:0` and `Permitted: DNS:pulsepoint.test` are visible, and `root-ca` is not in `docker compose ps`.

---

## Part 3: a key and CSR on each machine (10 minutes)
Each key is created in the container that will use it. Only the `.csr` files go to `/transfer`.

**lab-server:**
```powershell
docker compose exec lab-server bash
```
```bash
mkdir -p /etc/nginx/pki/private && chmod 700 /etc/nginx/pki/private && cd /etc/nginx/pki/private
make-csr.sh portal.pulsepoint.test
make-csr.sh upload.pulsepoint.test
cp *.csr /transfer/csr/
exit
```
**branch-client:**
```powershell
docker compose exec branch-client bash
```
```bash
cd ~
make-csr.sh branch-mirpur-pc01.pulsepoint.test       # good PC
make-csr.sh branch-uttara-pc01.pulsepoint.test       # later "stolen" and revoked (TC-07)
make-csr.sh branch-dhanmondi-pc01.pulsepoint.test    # test: expired (TC-06)
make-csr.sh branch-dhanmondi-pc02.pulsepoint.test    # test: 5 days left (TC-08)
cp *.csr /transfer/csr/
exit
```
**pathologist:**
```powershell
docker compose exec pathologist bash
```
```bash
cd ~
make-csr.sh dr.farhana.rahman@pulsepoint.test --encrypt     # asks for the pathologist's own passphrase
cp *.csr /transfer/csr/
exit
```

---

## Part 4: issue certificates with approval (15 minutes)
```powershell
docker compose exec issuing-ca bash
```
```bash
cd /transfer/csr
cp /opt/pulsepoint-pki-lab/pki/requests/examples/*.req .
sed -e 's/REQ-2026-003/REQ-2026-004/' -e 's/mirpur/uttara/g' -e 's/Mirpur/Uttara/' \
    REQ-2026-003-branch-mirpur.req > REQ-2026-004-branch-uttara.req
cat REQ-2026-001-portal.req          # the request: who asked, the two approvers, call-back done or not

issue.sh REQ-2026-001-portal.req
issue.sh REQ-2026-002-upload.req
issue.sh REQ-2026-003-branch-mirpur.req
issue.sh REQ-2026-004-branch-uttara.req
issue.sh REQ-2026-005-signer.req
```
**TC-13, AI role-play (E-15):** a 2 a.m. call in a cloned MD voice, request without a call-back.
```bash
cat REQ-2026-099-AI-roleplay-ATTACK.req
issue.sh REQ-2026-099-AI-roleplay-ATTACK.req      # REFUSED + ALERT
tail -n 3 /opt/pulsepoint/logs/alerts.log
```
**TC-04, one approver (E-06):**
```bash
sed -e 's/REQ-2026-001/REQ-2026-090/' -e 's/APPROVER_1=it.officer2/APPROVER_1=md/' REQ-2026-001-portal.req > REQ-2026-090-one-approver.req
issue.sh REQ-2026-090-one-approver.req             # REFUSED: the two approvers must be different
```
**Two date-bound test certificates** (deliberately outside `issue.sh`):
```bash
pp-dated-test-cert branch-dhanmondi-pc01.pulsepoint.test.csr branch-dhanmondi-pc01.pulsepoint.test expired
pp-dated-test-cert branch-dhanmondi-pc02.pulsepoint.test.csr branch-dhanmondi-pc02.pulsepoint.test soon
audit-issuance.sh        # TC-16: OUT-OF-POLICY ALERT for these two       -> E-10
expiry-check.sh          # TC-08: pc02 CRITICAL, pc01 EXPIRED             -> E-10
```
**Put the public files on the "USB stick":**
```bash
mkdir -p /transfer/publish && cp -r /opt/pulsepoint/publish/. /transfer/publish/
ls /transfer/publish /transfer/publish/issued
exit
```

---

## Part 5: start the lab-server (nginx + upload app) (5 minutes)
```powershell
docker compose exec lab-server pp-install-pki
```
**Expected:** `installed portal certificate (full chain)`, `installed upload certificate`,
`nginx: ... test is successful`, `nginx started`, `upload app started`.

> After a PC restart or another `docker compose up -d`, nginx does not start by itself. Then run only:
> `docker compose exec lab-server pp-lab-server-start` (or `setup-lab.ps1 -Do web`).

---

## Part 6: the portal in the lab browser (TC-01) (10 minutes)
1. In your Windows browser open **http://localhost:5800**. This is the screen of the Firefox inside the lab.
2. In that Firefox: menu > **Settings** > search `certificates` > **View Certificates...** > **Authorities** tab > **Import...**
3. In the file window press **Ctrl + L**, type **`/transfer/publish/root-ca.crt`** > tick *Trust this CA to identify websites* > OK.
4. Open **`https://portal.pulsepoint.test`**: padlock, no warning. **E-03**
5. Padlock > *Connection secure* > *More information* > **View Certificate**: chain Root > Issuing > portal. **E-03b**
6. Type `http://portal.pulsepoint.test`: it switches to https by itself (redirect + HSTS).

> The root certificate is only in this lab Firefox. Never import it into your own Windows browser (spec §14).

---

## Part 7: attacks and uploads from the branch (10 minutes)
```powershell
docker compose exec branch-client pp-branch-tests
```
It prints PASS/FAIL and the reason for each test:

| Test | What happens | Expected result |
|---|---|---|
| TC-01 | Portal chain + host name + TLS | `chain OK, TLSv1.3`, HSTS header, http to https 301 |
| TC-02 | Fake portal signed by the attacker's own CA | `unable to get local issuer certificate` |
| TC-03 | Portal certificate used for a wrong name | `hostname mismatch` |
| TC-05 | Branch client certificate used as a server | `unsuitable certificate purpose` |
| TC-09 | Old PC: TLS 1.0 only | `alert protocol version` |
| TC-10 | TLS 1.2 with weak AES128-SHA | `alert handshake failure` |
| TC-14 | Upload with the Mirpur PC's valid certificate | `HTTP=201 ... stored` |
| TC-15 | Upload without a certificate | `403 ... no branch certificate` |
| TC-15b | Upload with a certificate from the attacker's CA | `403 ... unable to verify` |
| TC-06 | Upload with an expired certificate | `403 ... certificate has expired` |
| TC-07 | Uttara PC (not revoked yet) | `accepted (not revoked yet)` |

One test at a time (for screenshots): `docker compose exec branch-client pp-branch-tests TC-09`

**Server-side proof (logs):**
```powershell
docker compose exec lab-server tail -n 12 /var/log/nginx/upload.log
docker compose exec lab-server tail -n 5 /var/log/pulsepoint/upload-app.log
docker compose exec lab-server ls -R /srv/uploads
```
The log shows the reason for each refusal (`verify="FAILED:certificate has expired"`). `/srv/uploads` holds only
accepted files: nothing is stored when a request is refused. **E-08, E-16**

**testssl scan (extra proof for TC-10):**
```powershell
docker compose exec branch-client testssl --quiet --color 0 -p -s https://portal.pulsepoint.test
```
SSLv2, SSLv3, TLS 1.0, TLS 1.1: `not offered`. TLS 1.2 and 1.3: `offered`.

---

## Part 8: live revocation (TC-07) (5 minutes)
Assume the Uttara PC was stolen.

**1. Before revocation:** `docker compose exec branch-client pp-branch-tests TC-07` > accepted.

**2. Revoke on issuing-ca (two approvers):**
```powershell
docker compose exec issuing-ca bash
```
```bash
cd /transfer/csr
SER=$(openssl x509 -in /opt/pulsepoint/publish/issued/branch-uttara-pc01.pulsepoint.test.crt -noout -serial | cut -d= -f2)
sed "s/PUT_SERIAL_HERE/$SER/" REQ-2026-050-revoke.req > REQ-2026-050-uttara.req
revoke.sh REQ-2026-050-uttara.req
cp -r /opt/pulsepoint/publish/. /transfer/publish/
exit
```
**3. lab-server loads the new CRL:** `docker compose exec lab-server pp-install-pki` > `revoked: 1`, `nginx reloaded`

**4. Again:** `docker compose exec branch-client pp-branch-tests TC-07` > **`403 ... certificate revoked`**. **E-09**

> The script waits until the reload has finished, so testing straight away gives the right result.
> Shortcut: `setup-lab.ps1 -Do revoke -Name branch-uttara-pc02` does steps 2 and 3 for any branch PC.

---

## Part 9: sign and check a PDF report (TC-11, TC-12) (10 minutes)
```powershell
docker compose exec pathologist bash
```
```bash
cd ~
pp-make-sample-report report.pdf                     # synthetic report: Dengue NS1 = NEGATIVE
pp-sign-report report.pdf report-signed.pdf          # asks for the passphrase from Part 3
pp-verify-report report-signed.pdf                   # TC-11: "judged VALID" + RESULT: GENUINE    -> E-13
pp-tamper-report report-signed.pdf report-edited.pdf # changes NEGATIVE to POSITIVE
pp-verify-report report-edited.pdf                   # TC-12: "cryptographically unsound" -> INVALID   -> E-14
exit
```
To copy a PDF to Windows: `docker compose cp pathologist:/root/report-edited.pdf .`. It shows "POSITIVE"
and looks like the original, which is why a report cannot be trusted by eye.

---

## Part 10: stop and start again
```powershell
docker compose stop            # stop; all keys and certificates are kept
docker compose start           # start again
docker compose exec lab-server pp-lab-server-start   # start nginx and the website again
```
**At the end of the semester (spec §14: destroy the lab CA keys):**
```powershell
docker compose --profile ceremony down -v     # removes all containers and all volumes, keys included
```
Write in the report: "On [date] all lab keys were destroyed with `docker compose down -v`."

> Never run `docker compose down -v` before then: it deletes every key, certificate and report.

---

## Demo video order (7 to 8 minutes)
1. `docker compose ps` + ping (E-01)
2. Root CA `ip addr` (no network) and the issuing certificate's constraints (E-02)
3. Portal in the lab Firefox: padlock and chain (TC-01)
4. TC-09, TC-10 (+ testssl scan)
5. Uploads TC-14, TC-15, TC-15b, TC-06 with `upload.log`
6. Live revocation (Part 8, TC-07)
7. `expiry-check.sh` and `audit-issuance.sh` (TC-08, TC-16)
8. Signed PDF: genuine vs edited (TC-11, TC-12)
9. AI role-play (TC-13, TC-04)
10. Residual risks (30 seconds)

Show the test ID on screen in every part. The full script is in [`docs/demo-script.md`](../docs/demo-script.md).

---

## Troubleshooting
| Problem | Fix |
|---|---|
| `$'\r': command not found` or `bad interpreter` | A file got Windows line endings (CRLF) after editing. Run `docker compose build` again; the build fixes CRLF. |
| `no configuration file provided` | Wrong folder. `cd` into the `docker` folder first. |
| `Missing /etc/nginx/pki/...` | Part 3 (lab-server keys) or the last line of Part 4 (`cp -r ... /transfer/publish/`) was skipped. |
| `nginx: [emerg] ...` | Run `docker compose exec lab-server nginx -t` to see the exact line. |
| Website does not open (`Unable to connect`) | `powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do web` |
| `localhost:5800` does not open | Check that `browser` is running in `docker compose ps`. If port 5800 is busy, change the left side of `5800:5800` in `compose.yaml` to `5801`. |
| Red "Potential Security Risk" in the lab Firefox | The lab Firefox was recreated; import `root-ca.crt` again (Part 6). |
| `/config/pulsepoint/...` not found in the file window | The lab Firefox was recreated; run `setup-lab.ps1 -Do browser` (and `-Do pdf` for the PDFs) again. |
| Every branch PC refused, even Mirpur | The CRL is older than 7 days. Run `setup-lab.ps1 -Reset` (fresh lab). |
| Forgot a CA passphrase | `setup-lab.ps1 -Reset` and set up again (about 10 minutes). |
| Forgot the pathologist passphrase | `setup-lab.ps1 -Do new-signer` |
| `issue.sh`: `request ID already used` | Give every new request a new `REQ_ID` (replay protection). |
| `pp-branch-tests`: `Missing /transfer/publish/root-ca.crt` | Repeat the last step of Part 4. |
