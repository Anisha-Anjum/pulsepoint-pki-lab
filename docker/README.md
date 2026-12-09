# PulsePoint lab in Docker — A to Z (Bangla guide)

এই গাইডটা উপর থেকে নিচে একবার মেনে চললে পুরো ল্যাব দাঁড়িয়ে যাবে, আর report-এর সব test (TC-01…TC-16) চালানো হয়ে যাবে।
প্রতিটা ধাপে লেখা আছে **কোথায় command দেবে**, **কী দেখার কথা**, আর **কোন screenshot (E-xx) নিতে হবে**।

> সব command, আর তাদের যা দেখানোর কথা, আগে থেকে পরীক্ষা করা: PKI script, nginx config, upload app আর PDF signing আসল nginx-এর ওপর চালানো হয়েছে।
> শুধু Docker image build-টা তোমার PC-তেই প্রথমবার হবে।

---

## ⚡ সহজ উপায়: এক command-এ সব (setup-lab.ps1)

`docker` ফোল্ডারে PowerShell খুলে:
```powershell
docker compose build
docker compose up -d
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1
```
শুরুতে তিনটা passphrase চাইবে (Issuing CA, Root CA, Pathologist), প্রতিটা দুবার। তারপর Part 1 থেকে 7 নিজে নিজে চলবে, আর প্রতিটা Part-এর পর থামবে যাতে screenshot (E-xx) নিতে পারো। তারপর:
```powershell
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke   # Part 8: live revocation (TC-07)
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf      # Part 9: signed report (TC-11, TC-12)
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do tests    # সব test আবার
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Reset       # সব মুছে নতুন করে
```
ব্রাউজারে দেখানোর জন্য (ভিডিও): `-Do browser` চালাও। এটা Uttara-র জন্য একটা নতুন PC 02 বানায়, প্রতিটা branch PC-র জন্য password দেওয়া .p12 ফাইল বানায়, আর ল্যাবের Firefox-এর `/config/pulsepoint` ফোল্ডারে রেখে দেয়। তারপর Firefox-এ Your Certificates > Import করে `https://upload.pulsepoint.test:8443/upload` খোলো (প্রতিটা PC-র জন্য নতুন private window), আর portal-এর "Check a report" পেজে PDF upload করো।

Part 6 (ল্যাবের Firefox-এ তালা চিহ্ন) হাতে করতে হয়, নিচে দেখো। নিচের Part-গুলো বোঝার জন্য, আর viva-তে "কোন command কী করে" বলার জন্য। Script ঠিক এগুলোই চালায় (`docker/bin/pp-step`)।

---

## 🌐 PulsePoint ওয়েবসাইট (sir-কে দেখানোর জন্য)

```powershell
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf    # একবার: PP-2026-0412 সই করে portal-এ রাখে
pwsh -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do web    # ওয়েবসাইট চালু, ল্যাবের আসল ডেটা সহ
```
তারপর ল্যাবের Firefox-এ (`http://localhost:5800`) খোলো `https://portal.pulsepoint.test` → **Sign in** → প্রতিটা role-এর জন্য এক-ক্লিক বাটন।
Pathologist কোনো report **Approve** করলে, সই করতে: `setup-lab.ps1 -Do sign` (key শুধু pathologist container-এ থাকে)।

---

## ল্যাবে কী কী আছে (Figure 3)

| Container | কাজ | Network |
|---|---|---|
| `root-ca` | Offline Root CA। শুধু ceremony-র সময় চালু হয়, তারপর মুছে যায়। | **কোনো network নেই** (`network_mode: none`) |
| `issuing-ca` | Certificate দেয়, revoke করে, CRL বানায় | lab (10.20.0.11) |
| `lab-server` | nginx: portal (443), upload mTLS (8443), CRL (80) + upload app | lab (10.20.0.20) |
| `branch-client` | ব্রাঞ্চের PC। upload, attack test, পুরোনো PC-র নকল | lab (10.20.0.30) |
| `pathologist` | Pathologist-এর PC। PDF report sign করে | lab (10.20.0.31) |
| `browser` | ল্যাবের ভেতরের Firefox। তোমার Windows browser-এ root cert কখনো ঢোকে না। | lab + শুধু screen দেখানোর জন্য `localhost:5800` |

* **lab network = `internal: true`**, মানে ইন্টারনেটে যাওয়ার রাস্তা নেই।
* **`usb` volume (`/transfer`)** হলো একটা USB stick-এর মতো। CSR, certificate আর CRL এর মাধ্যমে এক container থেকে আরেকটায় যায়। **Private key কখনো `/transfer`-এ যাবে না।**
* প্রতিটা container-এর key তার নিজের volume-এ থাকে।

---

## Part 0 — প্রস্তুতি (একবারই) ⏱ ২০–৪০ মিনিট

1. **Docker Desktop** install করো (Windows: WSL 2 backend)। চালু করো, নিচে বাঁ কোণে "Engine running" না দেখা পর্যন্ত অপেক্ষা করো।
2. প্রজেক্টের zip খুলে ফোল্ডারটা এমন জায়গায় রাখো যার path-এ **space নেই**, যেমন `C:\cse487\pulsepoint-pki-lab`।
3. **PowerShell** খুলে:
   ```powershell
   cd C:\cse487\pulsepoint-pki-lab\docker
   docker version
   ```
   Client আর Server দুটোরই version দেখালে ঠিক আছে।

> এরপর গাইডের **সব `docker compose ...` command এই `docker` ফোল্ডার থেকে দেবে।**

---

## Part 1 — Image build করা আর ল্যাব চালু করা ⏱ ১০–২০ মিনিট (প্রথমবার ইন্টারনেট লাগবে)

```powershell
docker compose build
docker compose up -d
docker compose ps
```
**কী দেখবে:** `issuing-ca`, `lab-server`, `branch-client`, `pathologist`, `browser` — পাঁচটাই *running*। `root-ca` তালিকায় **থাকবে না**, কারণ ওটা শুধু ceremony-র সময় চলে।

**Isolation পরীক্ষা (E-01):**
```powershell
docker compose exec branch-client ping -c 2 -W 2 8.8.8.8
docker compose exec branch-client ping -c 2 portal.pulsepoint.test
```
প্রথমটা **fail করবে** (ইন্টারনেট নেই), দ্বিতীয়টা **reply দেবে** (ল্যাবের ভেতরে যাওয়া যায়)।
📸 **E-01:** দুটো ping-এর output আর `docker compose ps` একসাথে।

---

## Part 2 — দুই স্তরের CA আর ceremony ⏱ ১৫ মিনিট

Passphrase চাইলে নিজে টাইপ করবে (স্ক্রিনে দেখা যাবে না)। **লিখে রাখো, ভুলে গেলে আবার শুরু করতে হবে।**
Root আর Issuing CA-র জন্য আলাদা passphrase দেবে।

> ⚠️ **Container-এর ভেতরে একবারে একটা লাইন paste করো, তারপর Enter।** একসাথে অনেক লাইন paste করলে পরের লাইনগুলো passphrase prompt-এ ঢুকে যায়।
> Passphrase কমপক্ষে ৪ অক্ষরের হবে, আর দুবার একই হতে হবে। ভুল হলে script বলবে `key NOT created`। তখন শুধু script-টা আবার চালাও।

### 2a. Issuing CA-র key আর CSR
```powershell
docker compose exec issuing-ca bash
```
Container-এর ভেতরে (`root@issuing-ca:~#`):
```bash
02-issuing-csr.sh
mkdir -p /transfer/csr && cp /opt/pulsepoint/issuing-ca/csr/issuing-ca.csr /transfer/csr/
exit
```

### 2b. Root CA ceremony (offline container)
```powershell
docker compose --profile ceremony run --rm root-ca bash
```
ভেতরে (`root@root-ca:~#`):
```bash
ip addr                       # শুধু "lo" দেখাবে: network নেই  → 📸 E-02 (প্রথম অংশ)
01-root-init.sh               # root key + 10-বছরের root cert
03-root-sign-issuing.sh /transfer/csr/issuing-ca.csr     # hash মিলিয়ে "yes" লিখবে
mkdir -p /transfer/root-out
cp /opt/pulsepoint/root-ca/certs/issuing-ca.crt /opt/pulsepoint/root-ca/root-ca.crt \
   /opt/pulsepoint/root-ca/crl/root-ca.crl /transfer/root-out/
exit                          # container মুছে যায় = root "বন্ধ"
```
Ceremony-র নিয়ম: দুজন সদস্য থাকবে। একজন 2a-র শেষে দেখানো CSR hash জোরে পড়বে, অন্যজন 2b-তে মিলিয়ে দেখবে। Build log-এ লিখে রাখো।

### 2c. Issuing CA বসানো
```powershell
docker compose exec issuing-ca bash
```
```bash
04-issuing-install.sh /transfer/root-out/issuing-ca.crt /transfer/root-out/root-ca.crt /transfer/root-out/root-ca.crl
openssl x509 -in /opt/pulsepoint/issuing-ca/issuing-ca.crt -noout -text | grep -A2 -E "Basic Constraints|Name Constraints"
exit
```
📸 **E-02:** `CA:TRUE, pathlen:0`, `Permitted: DNS:pulsepoint.test` দেখা যাচ্ছে, আর `docker compose ps`-এ root-ca নেই।

---

## Part 3 — প্রতিটা "যন্ত্রে" key আর CSR ⏱ ১০ মিনিট
Key যে container ব্যবহার করবে সেখানেই তৈরি হয়। শুধু `.csr` ফাইল `/transfer`-এ যায়।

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
make-csr.sh branch-mirpur-pc01.pulsepoint.test       # ভালো PC
make-csr.sh branch-uttara-pc01.pulsepoint.test       # পরে "চুরি", revoke হবে (TC-07)
make-csr.sh branch-dhanmondi-pc01.pulsepoint.test    # test: মেয়াদ শেষ (TC-06)
make-csr.sh branch-dhanmondi-pc02.pulsepoint.test    # test: ৫ দিন বাকি (TC-08)
cp *.csr /transfer/csr/
exit
```
**pathologist:**
```powershell
docker compose exec pathologist bash
```
```bash
cd ~
make-csr.sh dr.farhana.rahman@pulsepoint.test --encrypt     # নিজের passphrase দেবে
cp *.csr /transfer/csr/
exit
```

---

## Part 4 — অনুমোদন নিয়ে certificate দেওয়া ⏱ ১৫ মিনিট
```powershell
docker compose exec issuing-ca bash
```
```bash
cd /transfer/csr
cp /opt/pulsepoint-pki-lab/pki/requests/examples/*.req .
sed -e 's/REQ-2026-003/REQ-2026-004/' -e 's/mirpur/uttara/g' -e 's/Mirpur/Uttara/' \
    REQ-2026-003-branch-mirpur.req > REQ-2026-004-branch-uttara.req
cat REQ-2026-001-portal.req          # অনুরোধপত্র: কে চাইল, কে দুজন অনুমোদন দিল, call-back হয়েছে কিনা

issue.sh REQ-2026-001-portal.req
issue.sh REQ-2026-002-upload.req
issue.sh REQ-2026-003-branch-mirpur.req
issue.sh REQ-2026-004-branch-uttara.req
issue.sh REQ-2026-005-signer.req
```
**TC-13 — AI role-play (E-15):** রাত ২টায় MD-র নকল গলায় ফোন, call-back ছাড়া অনুরোধ।
```bash
cat REQ-2026-099-AI-roleplay-ATTACK.req
issue.sh REQ-2026-099-AI-roleplay-ATTACK.req      # REFUSED + ALERT আসবে
tail -n 3 /opt/pulsepoint/logs/alerts.log
```
**TC-04 — একজন approver (E-06):**
```bash
sed -e 's/REQ-2026-001/REQ-2026-090/' -e 's/APPROVER_1=it.officer2/APPROVER_1=md/' REQ-2026-001-portal.req > REQ-2026-090-one-approver.req
issue.sh REQ-2026-090-one-approver.req             # REFUSED: the two approvers must be different
```
**Test-এর জন্য তারিখ-বাঁধা দুটো certificate** (ইচ্ছে করে issue.sh এড়িয়ে):
```bash
pp-dated-test-cert branch-dhanmondi-pc01.pulsepoint.test.csr branch-dhanmondi-pc01.pulsepoint.test expired
pp-dated-test-cert branch-dhanmondi-pc02.pulsepoint.test.csr branch-dhanmondi-pc02.pulsepoint.test soon
audit-issuance.sh        # TC-16: এই দুটোর জন্য OUT-OF-POLICY ALERT → 📸 E-18
expiry-check.sh          # TC-08: pc02 CRITICAL, pc01 EXPIRED → 📸 E-10
```
**Public file-গুলো "USB"-তে রাখা:**
```bash
mkdir -p /transfer/publish && cp -r /opt/pulsepoint/publish/. /transfer/publish/
ls /transfer/publish /transfer/publish/issued
exit
```

---

## Part 5 — lab-server চালু করা (nginx + upload app) ⏱ ৫ মিনিট
```powershell
docker compose exec lab-server pp-install-pki
```
**কী দেখবে:** `installed portal certificate (full chain)`, `installed upload certificate`, `nginx: ... test is successful`, `nginx started`, `upload app started`।

> PC restart বা `docker compose up -d` আবার দিলে nginx নিজে থেকে চালু হয় না। তখন শুধু এটা দেবে:
> `docker compose exec lab-server pp-lab-server-start`

---

## Part 6 — ল্যাবের browser-এ portal (TC-01) ⏱ ১০ মিনিট
1. Windows-এর browser-এ খোলো **http://localhost:5800**। এটা ল্যাবের ভেতরের Firefox-এর screen।
2. সেই Firefox-এ: ☰ → **Settings** → উপরে search-এ লেখো `certificates` → **View Certificates…** → **Authorities** tab → **Import…**
3. ফাইল বেছে নাও **`/transfer/publish/root-ca.crt`** → ✅ *Trust this CA to identify websites* → OK।
4. Address bar-এ লেখো **`https://portal.pulsepoint.test`** → কোনো warning ছাড়া তালা চিহ্ন। 📸 **E-03**
5. তালা চিহ্নে click → *Connection secure* → *More information* → **View Certificate**। Chain দেখাবে Root → Issuing → portal। 📸 **E-03b**
6. লেখো `http://portal.pulsepoint.test`। নিজে থেকে https-এ চলে যাবে (HSTS/redirect)।

> Root cert শুধু এই ল্যাবের Firefox-এ। নিজের Windows browser-এ কখনো import করবে না (spec §14)।

---

## Part 7 — ব্রাঞ্চ থেকে আক্রমণ আর upload test ⏱ ১০ মিনিট
```powershell
docker compose exec branch-client pp-branch-tests
```
প্রতিটা test-এর PASS/FAIL আর কারণ দেখাবে:

| Test | কী হয় | ঠিক ফলাফল |
|---|---|---|
| TC-01 | Portal chain + hostname + TLS | `chain OK, TLSv1.3`, HSTS header, http→https 301 |
| TC-02 | Attacker-এর নিজের CA দিয়ে নকল portal | `unable to get local issuer certificate` |
| TC-03 | ভুল নামের জন্য portal cert | `hostname mismatch` |
| TC-05 | Branch client cert server হিসেবে | `unsuitable certificate purpose` |
| TC-09 | পুরোনো PC: শুধু TLS 1.0 | `alert protocol version` |
| TC-10 | TLS 1.2 + দুর্বল AES128-SHA | `alert handshake failure` |
| TC-14 | Mirpur PC-র ঠিক certificate দিয়ে upload | `HTTP=201 … stored` |
| TC-15 | Certificate ছাড়া upload | `403 … no branch certificate` |
| TC-15b | Attacker-এর CA-র cert দিয়ে upload | `403 … unable to verify` |
| TC-06 | মেয়াদোত্তীর্ণ cert দিয়ে upload | `403 … certificate has expired` |
| TC-07 | Uttara PC (এখনো revoke হয়নি) | `accepted (not revoked yet)` |

একটা একটা করে screenshot নিতে: `docker compose exec branch-client pp-branch-tests TC-09`

**Server-এর দিকের প্রমাণ (log):**
```powershell
docker compose exec lab-server tail -n 12 /var/log/nginx/upload.log
docker compose exec lab-server tail -n 5 /var/log/pulsepoint/upload-app.log
docker compose exec lab-server ls -R /srv/uploads
```
Log-এ প্রতিটা প্রত্যাখ্যানের কারণ থাকবে (`verify="FAILED:certificate has expired"`)। `/srv/uploads`-এ শুধু গৃহীত ফাইলগুলো থাকবে, মানে প্রত্যাখ্যাত হলে কিছুই store হয় না। 📸 **E-08, E-16, E-17**

**testssl scan (TC-10-এর অতিরিক্ত প্রমাণ, E-12):**
```powershell
docker compose exec branch-client testssl --quiet --color 0 -p -s https://portal.pulsepoint.test
```
SSLv2/SSLv3/TLS 1.0/TLS 1.1: `not offered`। TLS 1.2 আর 1.3: `offered`।

---

## Part 8 — Live revocation (TC-07) ⏱ ৫ মিনিট
ধরো Uttara-র PC চুরি হয়েছে।

**১. Revoke-এর আগে:** `docker compose exec branch-client pp-branch-tests TC-07` → accepted.

**২. issuing-ca-তে revoke (দুজনের অনুমোদন):**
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
**৩. lab-server নতুন CRL নেবে:** `docker compose exec lab-server pp-install-pki` → `revoked: 1`, `nginx reloaded`

**৪. আবার:** `docker compose exec branch-client pp-branch-tests TC-07` → **`403 … certificate revoked`**। 📸 **E-09**

> Script reload শেষ না হওয়া পর্যন্ত অপেক্ষা করে, তাই সঙ্গে সঙ্গে test করলেও ফলাফল ঠিক আসে।

---

## Part 9 — PDF report sign আর যাচাই (TC-11, TC-12) ⏱ ১০ মিনিট
```powershell
docker compose exec pathologist bash
```
```bash
cd ~
pp-make-sample-report report.pdf                     # synthetic report: Dengue NS1 = NEGATIVE
pp-sign-report report.pdf report-signed.pdf          # Part 3-এর passphrase চাইবে
pp-verify-report report-signed.pdf                   # TC-11: "judged VALID" + RESULT: GENUINE   📸 E-13
pp-tamper-report report-signed.pdf report-edited.pdf # NEGATIVE → POSITIVE বদলানো
pp-verify-report report-edited.pdf                   # TC-12: "cryptographically unsound" → INVALID  📸 E-14
exit
```
PDF ফাইলগুলো Windows-এ আনতে: `docker compose cp pathologist:/root/report-edited.pdf .`। খুললে "POSITIVE" দেখাবে, দেখতে আসলের মতোই। এটাই দেখায় কেন শুধু চোখে দেখে বিশ্বাস করা যায় না।

---

## Part 10 — বন্ধ করা আর পরে আবার চালু করা
```powershell
docker compose stop            # বন্ধ, সব key/cert থেকে যায়
docker compose start           # আবার চালু
docker compose exec lab-server pp-lab-server-start   # nginx আবার চালু
```
**সেমিস্টার শেষে (spec §14: lab CA key নষ্ট করা):**
```powershell
docker compose --profile ceremony down -v     # সব container + সব volume (key সহ) মুছে যাবে
```
Report-এ লিখবে: "On [date] all lab keys were destroyed with `docker compose down -v`."

---

## Demo video-র ক্রম (৭–৮ মিনিট)
১. `docker compose ps` + ping (E-01) → ২. root-ca-র `ip addr`, কোনো network নেই, issuing cert-এর constraints (E-02) → ৩. ল্যাবের Firefox-এ portal, তালা চিহ্ন, chain → ৪. TC-09, TC-10 (+ testssl scan) → ৫. `pp-branch-tests` TC-14, 15, 15b, 06, পাশে `upload.log` → ৬. Live revoke (Part 8) → ৭. `expiry-check.sh` → ৮. PDF genuine vs edited → ৯. AI role-play TC-13 → ১০. বাকি ঝুঁকি (৩০ সেকেন্ড)।
প্রতিটা অংশে স্ক্রিনের কোণে test ID লিখে রাখো।

---

## সমস্যা হলে
| সমস্যা | সমাধান |
|---|---|
| `$'\r': command not found` বা `bad interpreter` | Windows-এ ফাইল edit করার পর CRLF ঢুকেছে। `docker compose build` আবার দাও (build CRLF ঠিক করে দেয়)। |
| `Missing /etc/nginx/pki/...` | Part 3 (lab-server key) বা Part 4-এর শেষ লাইন (`cp -r … /transfer/publish/`) বাদ পড়েছে। |
| `nginx: [emerg] ...` | `docker compose exec lab-server nginx -t` চালিয়ে আসল লাইনটা দেখো, তারপর আমাকে screenshot পাঠাও। |
| `localhost:5800` খোলে না | `docker compose ps`-এ browser চলছে কিনা দেখো। Port অন্য কিছু ব্যবহার করলে `compose.yaml`-এ `5800:5800`-এর বাঁ দিকেরটা `5801` করো। |
| CA passphrase ভুলে গেছ | `docker compose --profile ceremony down -v` → Part 1 থেকে আবার (১০ মিনিট)। |
| `issue.sh`: `request ID already used` | প্রতিটা নতুন অনুরোধে নতুন `REQ_ID` দাও (replay protection)। |
| `pp-branch-tests`: `Missing /transfer/publish/root-ca.crt` | Part 4-এর শেষ ধাপ আবার করো। |

যেকোনো ধাপে আটকালে command আর পুরো output-এর screenshot পাঠাও।
