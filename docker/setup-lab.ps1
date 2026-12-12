<#
  PulsePoint lab - setup and demo helper for Windows PowerShell / PowerShell 7.

  Run it from the "docker" folder of the project:

    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1              # Parts 1-7: CAs, keys, certificates, nginx, all tests
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke   # Part 8: live revocation of the Uttara PC (TC-07)
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf      # Part 9: signed report, genuine vs edited (TC-11, TC-12)
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do browser  # certificate files for the lab Firefox (browser demo)
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke -Name branch-uttara-pc02   # revoke another PC live
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do web     # start the PulsePoint website with live lab data
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do sign    # sign the reports the pathologist approved on the website
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do new-signer  # forgot the pathologist passphrase: new key + certificate
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do tests    # run all branch tests again + server log
    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Reset       # delete ALL lab keys/certificates and set up again

  It stops after each part so you can take the screenshot (E-xx) for the report.
  Add -NoPause to run without stopping.
#>
param(
    [ValidateSet('setup', 'revoke', 'pdf', 'tests', 'browser', 'new-signer', 'web', 'sign')]
    [string]$Do = 'setup',
    [ValidateSet('branch-uttara-pc01', 'branch-uttara-pc02', 'branch-mirpur-pc01')]
    [string]$Name = 'branch-uttara-pc01',
    [switch]$Reset,
    [switch]$NoPause
)

Set-Location -Path $PSScriptRoot

function Show-Part([string]$Text) {
    Write-Host ''
    Write-Host ('=' * 72) -ForegroundColor Cyan
    Write-Host ('  ' + $Text) -ForegroundColor Cyan
    Write-Host ('=' * 72) -ForegroundColor Cyan
}

function Wait-Shot([string]$Evidence) {
    if ($NoPause) { return }
    Write-Host ''
    $null = Read-Host ('  >> Take the screenshot now: ' + $Evidence + '   (then press Enter)')
}

function ConvertTo-Plain($Secure) {
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

function Read-Pass([string]$Label, [bool]$Confirm) {
    while ($true) {
        $p1 = ConvertTo-Plain (Read-Host -Prompt ('  ' + $Label + ' passphrase (at least 4 characters; typing stays hidden)') -AsSecureString)
        if ($p1.Length -lt 4) { Write-Host '  Too short - try again.' -ForegroundColor Yellow; continue }
        if (-not $Confirm) { return $p1 }
        $p2 = ConvertTo-Plain (Read-Host -Prompt ('  Type the ' + $Label + ' passphrase again') -AsSecureString)
        if ($p1 -ceq $p2) { return $p1 }
        Write-Host '  The two entries are different - try again.' -ForegroundColor Yellow
    }
}

# Run one command inside a running container:  Invoke-Lab issuing-ca 'pp-step issuing-csr' @('ISSUING_CA_PASS=...')
function Invoke-Lab([string]$Service, [string]$Command, [string[]]$Vars = @(), [switch]$AllowFail) {
    $a = @('compose', 'exec', '-T')
    foreach ($v in $Vars) { $a += @('-e', $v) }
    $a += $Service
    $a += ($Command -split ' ')
    & docker @a
    if ($LASTEXITCODE -ne 0 -and -not $AllowFail) {
        Write-Host ''
        Write-Host ('  [STOPPED] "' + $Command + '" failed in ' + $Service + '. Send a screenshot of the lines above.') -ForegroundColor Red
        exit 1
    }
}

# Run one command in a fresh, network-less root CA container (it is removed afterwards)
function Invoke-Root([string]$Command, [string[]]$Vars = @()) {
    $a = @('compose', '--profile', 'ceremony', 'run', '--rm', '-T')
    foreach ($v in $Vars) { $a += @('-e', $v) }
    $a += 'root-ca'
    $a += ($Command -split ' ')
    & docker @a
    if ($LASTEXITCODE -ne 0) {
        Write-Host ''
        Write-Host ('  [STOPPED] "' + $Command + '" failed in root-ca. Send a screenshot of the lines above.') -ForegroundColor Red
        exit 1
    }
}

# The lab publishes the signed original on the portal under its report ID
function Publish-Report {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('pp-' + [guid]::NewGuid().ToString('N') + '.pdf')
    & docker compose cp 'pathologist:/root/report-signed.pdf' $tmp 2>$null
    if ($LASTEXITCODE -ne 0) { Write-Host '  No signed report yet - run -Do pdf first.' -ForegroundColor Yellow; return }
    & docker compose exec -T lab-server mkdir -p /srv/uploads/published-reports
    & docker compose cp $tmp 'lab-server:/srv/uploads/published-reports/PP-2026-0412.pdf'
    Remove-Item -Force $tmp
    Write-Host '  Published: search PP-2026-0412 on https://portal.pulsepoint.test/verify' -ForegroundColor Green
}

# Copy files from a lab container into the lab Firefox (/config/pulsepoint), through a temp folder
function Send-ToBrowser([string]$Service, [string[]]$Paths) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('pp-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    & docker compose exec -T browser mkdir -p /config/pulsepoint | Out-Null
    foreach ($p in $Paths) {
        $leaf = Split-Path $p -Leaf
        & docker compose cp ($Service + ':' + $p) (Join-Path $tmp $leaf) 2>$null
        if ($LASTEXITCODE -eq 0) {
            & docker compose cp (Join-Path $tmp $leaf) ('browser:/config/pulsepoint/' + $leaf)
            Write-Host ('  copied ' + $leaf + ' into the lab Firefox (/config/pulsepoint)') -ForegroundColor Green
        }
    }
    & docker compose exec -T browser chmod -R 755 /config/pulsepoint 2>$null
    Remove-Item -Recurse -Force $tmp
}

# ---------------------------------------------------------------------
Show-Part 'Starting the lab containers'
& docker compose up -d
if ($LASTEXITCODE -ne 0) { Write-Host '  Docker is not running or the build failed. Start Docker Desktop and run: docker compose build' -ForegroundColor Red; exit 1 }

& docker compose exec -T issuing-ca pp-step is-setup
$ready = ($LASTEXITCODE -eq 0)

if ($Do -ne 'setup') {
    if (-not $ready) { Write-Host '  The PKI is not set up yet. Run the setup first: powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1' -ForegroundColor Red; exit 1 }
    Invoke-Lab lab-server 'pp-lab-server-start'
}

# =====================================================================
if ($Do -eq 'tests') {
    Show-Part 'Part 7 - Branch tests against the real lab-server'
    Invoke-Lab branch-client 'pp-branch-tests' -AllowFail
    Show-Part 'Server side: nginx upload log (reason for every refusal)'
    Invoke-Lab lab-server 'tail -n 15 /var/log/nginx/upload.log'
    Invoke-Lab lab-server 'ls -R /srv/uploads'
    Wait-Shot 'E-03 ... E-17 (one screenshot per test block, plus the log)'
    exit 0
}

if ($Do -eq 'revoke') {
    Show-Part ('Part 8 - Live revocation of ' + $Name + ' (TC-07)')
    $iss = Read-Pass 'ISSUING CA' $false
    $tc07 = ($Name -eq 'branch-uttara-pc01')
    if ($tc07) {
        Write-Host '  1) Before revocation - the Uttara PC can still upload:' -ForegroundColor Cyan
        Invoke-Lab branch-client 'pp-branch-tests TC-07' -AllowFail
    }
    Write-Host '  2) Revoke it on the issuing CA (two approvers) and publish a new CRL:' -ForegroundColor Cyan
    Invoke-Lab issuing-ca ('pp-step revoke-branch ' + $Name) @("ISSUING_CA_PASS=$iss")
    Write-Host '  3) lab-server loads the new CRL:' -ForegroundColor Cyan
    Invoke-Lab lab-server 'pp-install-pki'
    if ($tc07) {
        Write-Host '  4) After revocation - the same PC is refused:' -ForegroundColor Cyan
        Invoke-Lab branch-client 'pp-branch-tests TC-07' -AllowFail
        Wait-Shot 'E-09 (accepted before, "certificate revoked" after)'
    } else {
        Write-Host ''
        Write-Host ('  Done. In the lab Firefox open a NEW private window, go to https://upload.pulsepoint.test:8443/upload') -ForegroundColor Green
        Write-Host ('  and choose the certificate of ' + $Name + ': it is now refused (certificate revoked).') -ForegroundColor Green
    }
    exit 0
}

if ($Do -eq 'web') {
    Show-Part 'PulsePoint website - live data from the lab'
    Invoke-Lab issuing-ca 'pp-step publish'
    Invoke-Lab lab-server 'pp-install-pki'
    Publish-Report
    Write-Host ''
    Write-Host '  Website ready. In the lab Firefox (http://localhost:5800) open:  https://portal.pulsepoint.test' -ForegroundColor Green
    Write-Host '  Sign in with the demo buttons on the Sign in page (one per role).'
    exit 0
}

if ($Do -eq 'sign') {
    Show-Part 'Sign the reports the pathologist approved on the website'
    $ids = @(& docker compose exec -T lab-server pp-step approved-reports | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^PP-\d{4}-\d{4}$' })
    if ($ids.Count -eq 0) {
        Write-Host '  Nothing to sign. On the website: Pathologist > Approve a report first.' -ForegroundColor Yellow
        exit 0
    }
    Write-Host ('  Approved and waiting: ' + ($ids -join ', '))
    $sig = Read-Pass 'PATHOLOGIST signing key' $false
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('pp-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    & docker compose exec -T pathologist mkdir -p /root/sign-in /root/sign-out | Out-Null
    foreach ($id in $ids) {
        & docker compose cp ('lab-server:/srv/uploads/webapp/pending/' + $id + '.pdf') (Join-Path $tmp ($id + '.pdf'))
        & docker compose cp (Join-Path $tmp ($id + '.pdf')) ('pathologist:/root/sign-in/' + $id + '.pdf')
    }
    Write-Host '  The key stays on the pathologist workstation; only the PDFs travel:' -ForegroundColor Cyan
    Invoke-Lab pathologist 'pp-step sign-batch' @("SIGNER_PASS=$sig")
    foreach ($id in $ids) {
        $f = Join-Path $tmp ($id + '-signed.pdf')
        & docker compose cp ('pathologist:/root/sign-out/' + $id + '.pdf') $f
        & docker compose cp $f ('lab-server:/srv/uploads/published-reports/' + $id + '.pdf')
        Write-Host ('  published ' + $id + ' on the portal') -ForegroundColor Green
    }
    Remove-Item -Recurse -Force $tmp
    Write-Host '  Refresh the website: the reports now show Signed, and Verify says GENUINE.' -ForegroundColor Green
    exit 0
}

if ($Do -eq 'new-signer') {
    Show-Part 'Forgotten pathologist passphrase: new signing key, old certificate revoked'
    $iss = Read-Pass 'ISSUING CA' $false
    Write-Host '  Choose a NEW pathologist passphrase and write it down:'
    $sig = Read-Pass 'NEW PATHOLOGIST signing key' $true
    Invoke-Lab pathologist 'pp-step new-signer-key' @("DEVICE_KEY_PASS=$sig")
    Invoke-Lab issuing-ca 'pp-step issue-new-signer' @("ISSUING_CA_PASS=$iss")
    Invoke-Lab lab-server 'pp-install-pki'
    Write-Host ''
    Write-Host '  Done. Now run:  powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf   (with the NEW passphrase)' -ForegroundColor Green
    exit 0
}

if ($Do -eq 'browser') {
    Show-Part 'Browser demo - a replacement PC, and certificate files for the lab Firefox'
    $iss = Read-Pass 'ISSUING CA' $false
    Write-Host ''
    Write-Host '  Now choose a NEW password for the browser certificate files (.p12).'
    Write-Host '  Firefox asks for it when you import a file. Use a 4th password, not one of the CA passphrases.'
    $p12 = Read-Pass 'BROWSER FILE' $true
    Write-Host '  1) Uttara gets a replacement PC (PC 02) with a NEW key - item 2 of the key-compromise checklist:' -ForegroundColor Cyan
    Invoke-Lab branch-client 'pp-step replacement-key'
    Invoke-Lab issuing-ca 'pp-step issue-replacement' @("ISSUING_CA_PASS=$iss")
    Write-Host '  2) lab-server reloads (new web pages, current CRL):' -ForegroundColor Cyan
    Invoke-Lab lab-server 'pp-install-pki'
    Write-Host '  3) One password-protected .p12 file per branch PC:' -ForegroundColor Cyan
    Invoke-Lab branch-client 'pp-step browser-certs' @("P12_PASS=$p12")
    Write-Host '  4) Copy them, and the signed reports if they exist, into the lab Firefox:' -ForegroundColor Cyan
    $files = @('branch-mirpur-pc01.p12', 'branch-uttara-pc01.p12', 'branch-uttara-pc02.p12', 'branch-dhanmondi-pc01.p12', 'specimen-form.txt') | ForEach-Object { '/root/browser-certs/' + $_ }
    Send-ToBrowser branch-client $files
    Send-ToBrowser pathologist @('/root/report-signed.pdf', '/root/report-edited.pdf')
    Publish-Report
    Write-Host ''
    Write-Host '  Ready. In the lab Firefox (http://localhost:5800) the files are in /config/pulsepoint' -ForegroundColor Green
    Write-Host '  Import the .p12 files under Settings > Certificates > View Certificates > Your Certificates > Import'
    exit 0
}

if ($Do -eq 'pdf') {
    Show-Part 'Part 9 - Signed lab report (TC-11 genuine, TC-12 edited copy)'
    $sig = Read-Pass 'PATHOLOGIST signing key' $false
    Invoke-Lab pathologist 'pp-step pdf-sign' @("SIGNER_PASS=$sig")
    Wait-Shot 'E-13 (judged VALID, RESULT: GENUINE)'
    Invoke-Lab pathologist 'pp-step pdf-tamper'
    Wait-Shot 'E-14 (cryptographically unsound, judged INVALID)'
    & docker compose cp pathologist:/root/report-signed.pdf .\report-signed.pdf
    & docker compose cp pathologist:/root/report-edited.pdf .\report-edited.pdf
    Write-Host '  Copied report-signed.pdf and report-edited.pdf into this folder. Open both: they look alike, but only one is genuine.' -ForegroundColor Green
    Send-ToBrowser pathologist @('/root/report-signed.pdf', '/root/report-edited.pdf')
    Publish-Report
    exit 0
}

# =====================================================================
#  SETUP (Parts 1-7)
# =====================================================================
if ($ready -and -not $Reset) {
    Write-Host ''
    Write-Host '  The lab is already set up. Next:' -ForegroundColor Green
    Write-Host '    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do tests'
    Write-Host '    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke'
    Write-Host '    powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf'
    Write-Host '  To delete everything and start again: add -Reset'
    exit 0
}

if ($ready -and $Reset) {
    Write-Host ''
    $ans = Read-Host '  -Reset deletes ALL lab keys and certificates. Type YES to continue'
    if ($ans -ne 'YES') { Write-Host '  Nothing changed.'; exit 0 }
}

Show-Part 'Clearing any half-finished state'
Invoke-Lab issuing-ca 'pp-step reset-issuing'
Invoke-Root 'pp-step reset-root'
Invoke-Lab lab-server 'pp-step reset-server'
Invoke-Lab branch-client 'pp-step reset-device'
Invoke-Lab pathologist 'pp-step reset-device'

Show-Part 'Passphrases (write them down - you need them again for revoke and pdf)'
Write-Host '  Use THREE different passphrases.'
$iss  = Read-Pass 'ISSUING CA' $true
$root = Read-Pass 'ROOT CA' $true
$sig  = Read-Pass 'PATHOLOGIST signing key' $true
$issEnv = "ISSUING_CA_PASS=$iss"

Show-Part 'Part 1 - Isolation: no internet, but the lab machines see each other'
Invoke-Lab branch-client 'pp-step isolation'
& docker compose ps
Wait-Shot 'E-01 (internet ping fails, portal ping works, no root-ca container in the list)'

Show-Part 'Part 2a - Issuing CA makes its key and its certificate request (CSR)'
Invoke-Lab issuing-ca 'pp-step issuing-csr' @($issEnv)

Show-Part 'Part 2b - Root CA ceremony in an offline container (no network)'
Invoke-Root 'pp-step root-ceremony' @("ROOT_CA_PASS=$root")

Show-Part 'Part 2c - Issuing CA installs the certificate signed by the root'
Invoke-Lab issuing-ca 'pp-step issuing-install' @($issEnv)
& docker compose ps
Wait-Shot 'E-02 (root container: only "lo"; issuing CA: CA:TRUE pathlen:0, Permitted DNS:pulsepoint.test; no root-ca running)'

Show-Part 'Part 3 - Every machine makes its OWN key; only the CSR leaves it'
Invoke-Lab lab-server 'pp-step server-keys'
Invoke-Lab branch-client 'pp-step branch-keys'
Invoke-Lab pathologist 'pp-step signer-key' @("DEVICE_KEY_PASS=$sig")

Show-Part 'Part 4 - Issuing certificates with two approvers'
Invoke-Lab issuing-ca 'pp-step issue-all' @($issEnv)

Show-Part 'Part 4 - Attacks on issuance: AI voice role-play (TC-13) and one approver (TC-04)'
Invoke-Lab issuing-ca 'pp-step attack-ai' @($issEnv)
Wait-Shot 'E-15 (TC-13 REFUSED) and E-06 (TC-04 REFUSED)'

Show-Part 'Part 4 - Test certificates, issuance audit (TC-16) and expiry warnings (TC-08)'
Invoke-Lab issuing-ca 'pp-step test-certs' @($issEnv)
Invoke-Lab issuing-ca 'pp-step audit'
Wait-Shot 'E-18 (OUT-OF-POLICY alerts) and E-10 (EXPIRED / CRITICAL lines)'
Invoke-Lab issuing-ca 'pp-step publish'

Show-Part 'Part 5 - lab-server: install certificates, start nginx and the upload app'
Invoke-Lab lab-server 'pp-install-pki'

Show-Part 'Part 7 - Attacks and uploads from the branch PC'
Invoke-Lab branch-client 'pp-branch-tests' -AllowFail
Show-Part 'Server side: nginx upload log'
Invoke-Lab lab-server 'tail -n 12 /var/log/nginx/upload.log'
Wait-Shot 'E-03 ... E-17 (one screenshot per test block, plus the log)'

Show-Part 'DONE - next steps'
Write-Host '  Part 6 (padlock, by hand): open http://localhost:5800 in your normal browser. In that lab Firefox:'
Write-Host '     Settings > search "certificates" > View Certificates > Authorities > Import >'
Write-Host '     /transfer/publish/root-ca.crt > tick "Trust this CA to identify websites" > OK'
Write-Host '     then open https://portal.pulsepoint.test   (screenshot E-03: padlock + certificate chain)'
Write-Host '  Part 8: powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do revoke'
Write-Host '  Part 9: powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do pdf'
