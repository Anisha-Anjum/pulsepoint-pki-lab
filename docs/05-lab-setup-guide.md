# 5. Lab setup guide (spec §6) — VirtualBox, 4 VMs

> **Superseded:** the group builds the lab in **Docker**. Follow [`../docker/README.md`](../docker/README.md). This VirtualBox version is kept only as an alternative.

Target topology: **Figure 3**. Everything below is done on the group's strongest laptop (≥ 8 GB RAM; 16 GB recommended).

| VM | Hostname | IP (internal) | OS | RAM / disk | Role |
|---|---|---|---|---|---|
| 1 | `root-ca` | 10.20.0.10 | Ubuntu Server LTS | 1 GB / 10 GB | Offline root — **powered off** except ceremonies |
| 2 | `issuing-ca` | 10.20.0.11 | Ubuntu Server LTS | 1 GB / 10 GB | Online issuing CA, scripts, logs |
| 3 | `lab-server` | 10.20.0.20 | Ubuntu Server LTS | 2 GB / 15 GB | nginx (portal, upload, crl) + Flask apps |
| 4 | `branch-client` | 10.20.0.30 | Ubuntu Desktop LTS | 2–3 GB / 25 GB | Firefox, curl, testssl.sh, Wireshark, PDF reader; plays every branch and the old PC |

> Use Ubuntu **24.04 LTS** or **26.04 LTS** (whichever the group has). Same version on all server VMs.

## Step 1 — Base VM (≈ 40 min)

1. Install VirtualBox. Create VM `ubuntu-base` (Ubuntu Server ISO), 1 GB RAM, 2 CPU, 10 GB disk.
2. Network: **Adapter 1 = NAT** (internet, only for installing packages). **Adapter 2 = Internal Network**, name `pulsepoint-lab`.
3. Install Ubuntu Server (tick **OpenSSH server**). User: your own first name.
4. Update and install the common tools:
   ```bash
   sudo apt update && sudo apt -y upgrade
   sudo apt -y install openssl git curl vim
   git clone https://github.com/<your-org>/pulsepoint-pki-lab.git ~/pulsepoint-pki-lab
   ```
5. Shut down. Take snapshot **"clean base"**.

## Step 2 — Clone the servers (≈ 15 min)

Right-click `ubuntu-base` → **Clone** → *Full clone*, MAC policy **"Generate new MAC addresses for all network adapters"**. Make `root-ca`, `issuing-ca`, `lab-server`. For each clone set the hostname and static IP:

```bash
sudo hostnamectl set-hostname issuing-ca            # root-ca / issuing-ca / lab-server
sudo tee /etc/netplan/60-lab.yaml >/dev/null <<'EOF'
network:
  version: 2
  ethernets:
    enp0s8:                     # adapter 2 (check the name with: ip -br a)
      addresses: [10.20.0.11/24]    # .10 root-ca, .11 issuing-ca, .20 lab-server
EOF
sudo chmod 600 /etc/netplan/60-lab.yaml && sudo netplan apply
```

Add the lab names on **every** VM (there is no DNS server in the lab):

```bash
sudo tee -a /etc/hosts >/dev/null <<'EOF'
10.20.0.10  root-ca
10.20.0.11  issuing-ca
10.20.0.20  lab-server portal.pulsepoint.test upload.pulsepoint.test crl.pulsepoint.test
10.20.0.30  branch-client
EOF
```

`lab-server` only: `sudo apt -y install nginx python3-flask`

## Step 3 — Branch client (≈ 40 min)

New VM `branch-client` from the **Ubuntu Desktop** ISO, 2–3 GB RAM, same two adapters. Static IP `10.20.0.30` (Settings → Network → IPv4 → Manual), same `/etc/hosts` lines. Then:

```bash
sudo apt -y install git curl wireshark okular python3-pip
git clone https://github.com/drwetter/testssl.sh.git ~/testssl.sh
git clone https://github.com/<your-org>/pulsepoint-pki-lab.git ~/pulsepoint-pki-lab
pip install --break-system-packages pyhanko pyhanko-certvalidator   # PDF signing/verification (Phase 6)
```

## Step 4 — Isolate the lab (spec §6: "keep it isolated")

When all packages are installed, on **every** VM: Settings → Network → **Adapter 1 (NAT) → untick "Enable Network Adapter"**. Only the internal network remains.

For **root-ca** also untick **"Cable Connected"** on Adapter 2. Re-connect it only during a ceremony, then disconnect and power off.

**Evidence E-01:** on branch-client run `ping -c2 8.8.8.8` (fails) and `ping -c2 portal.pulsepoint.test` (works). Screenshot VirtualBox showing root-ca *Powered Off*.

Take snapshot **"isolated, before PKI"** on every VM.

## Step 5 — Build the PKI (≈ 45 min, Phase 3)

Before touching the real VMs, run the self-test on any Linux machine: `./tests/pki-selftest.sh` → must end `FAIL: 0`.

```bash
# root-ca (cable connected for this step only)
sudo PKI_HOME=/opt/pulsepoint ~/pulsepoint-pki-lab/pki/scripts/root-ca/01-root-init.sh

# issuing-ca
sudo PKI_HOME=/opt/pulsepoint ~/pulsepoint-pki-lab/pki/scripts/issuing-ca/02-issuing-csr.sh
scp /opt/pulsepoint/issuing-ca/csr/issuing-ca.csr <you>@root-ca:/tmp/      # CSR only, never the key

# root-ca — ceremony (two members present; one reads the CSR hash aloud)
sudo PKI_HOME=/opt/pulsepoint ~/pulsepoint-pki-lab/pki/scripts/root-ca/03-root-sign-issuing.sh /tmp/issuing-ca.csr
scp /opt/pulsepoint/root-ca/{certs/issuing-ca.crt,root-ca.crt,crl/root-ca.crl} <you>@issuing-ca:/tmp/
# → disconnect cable, power off root-ca, write the ceremony in the build log

# issuing-ca
sudo PKI_HOME=/opt/pulsepoint ~/pulsepoint-pki-lab/pki/scripts/issuing-ca/04-issuing-install.sh \
     /tmp/issuing-ca.crt /tmp/root-ca.crt /tmp/root-ca.crl
```

Then for each device: run `make-csr.sh <name>` **on that device**, copy the `.csr` to issuing-ca, fill a request form (see `pki/requests/examples/`), and run `issue.sh`. Copy the issued certificate back.

Install cron jobs on issuing-ca:
```bash
sudo tee /etc/cron.d/pulsepoint >/dev/null <<'EOF'
0 2 * * *   root PKI_HOME=/opt/pulsepoint /home/<you>/pulsepoint-pki-lab/pki/scripts/issuing-ca/gencrl.sh
0 8 * * *   root PKI_HOME=/opt/pulsepoint /home/<you>/pulsepoint-pki-lab/pki/scripts/issuing-ca/expiry-check.sh
*/5 * * * * root PKI_HOME=/opt/pulsepoint /home/<you>/pulsepoint-pki-lab/pki/scripts/issuing-ca/audit-issuance.sh
EOF
sudo chattr +a /opt/pulsepoint/logs/issuance.log /opt/pulsepoint/logs/alerts.log   # append-only
```

## Rules while working (spec §6, §14)

* The lab root certificate goes **only** into branch-client's Firefox / trust store — never your everyday laptop or browser.
* `/opt/pulsepoint` is outside the git repo; `.gitignore` also blocks `*.key`. Never screenshot a key file or type a passphrase on camera.
* Every action goes in `docs/templates/build-log.md` (date, member, what, why). Every screenshot is named `E-xx` and listed in `evidence/README.md`.
* Snapshot before every big change.
* End of semester: destroy CA keys (`shred -u`), delete VMs, remove the root cert from branch-client, and state this in the report.
