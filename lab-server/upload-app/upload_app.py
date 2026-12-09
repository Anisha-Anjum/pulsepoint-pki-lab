#!/usr/bin/env python3
"""PulsePoint lab-server app (runs behind nginx, listens only on 127.0.0.1:5001).

Two jobs:
  1. Branch uploads  (https://upload.pulsepoint.test:8443/upload, mutual TLS)
     nginx checks the branch PC's certificate and passes the result in headers.
     Only nginx can reach this app, so nobody outside can fake those headers.
     As a second layer the app still refuses anything nginx did not mark SUCCESS,
     and stores files per branch with a log line naming the branch certificate.
  2. Report check    (https://portal.pulsepoint.test/check, no login)
     A doctor uploads a PDF; the server checks the pathologist's signature
     against the PulsePoint root only, plus the CRL, and says GENUINE or NOT.

Browsers get HTML pages; command-line tools (curl) get JSON / plain text,
so the automated tests and the browser demo use exactly the same code.
"""
import datetime, html, json, os, re, subprocess, tempfile, uuid
from flask import Flask, request, jsonify, Response, send_file
from werkzeug.utils import secure_filename

UPLOAD_ROOT = os.environ.get("PP_UPLOAD_ROOT", "/srv/uploads")
LOG_FILE = os.environ.get("PP_UPLOAD_LOG", "/var/log/pulsepoint/upload-app.log")
REPORTS = os.environ.get("PP_REPORTS", "/srv/uploads/published-reports")   # signed originals, by report ID
REPORT_ID = re.compile(r"^PP-\d{4}-\d{4}$")
BRANCH_CN = re.compile(r"CN=(branch-(mirpur|uttara|dhanmondi)-pc\d{2})\.pulsepoint\.test")

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 10 * 1024 * 1024


def log(event, **fields):
    os.makedirs(os.path.dirname(LOG_FILE), exist_ok=True)
    fields["time"] = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
    fields["event"] = event
    with open(LOG_FILE, "a") as f:
        f.write(json.dumps(fields) + "\n")


def wants_html():
    return "text/html" in request.headers.get("Accept", "")


# ---------------------------------------------------------------- HTML pages
CSS = """
:root{--navy:#172554;--navy2:#1e3a8a;--pulse:#fb7185;--ink:#1c2333;--muted:#5b6476;--line:#dde3ee;
--ok:#1f7a4d;--okbg:#e8f5ee;--bad:#b3261e;--badbg:#fdecea}
*{box-sizing:border-box}body{margin:0;font-family:"Noto Sans","Segoe UI",system-ui,Arial,sans-serif;color:var(--ink);background:#fbfcfe;line-height:1.55}
header{background:var(--navy);color:#fff}header .w{display:flex;align-items:center;gap:.7rem;padding:.9rem 1.25rem}
header strong{font-family:"Noto Serif",Georgia,serif;font-size:1.15rem}header span{opacity:.75;font-size:.9rem}
.w{max-width:52rem;margin:0 auto;padding:0 1.25rem}main{padding:2.2rem 0 3rem}
h1{font-family:"Noto Serif",Georgia,serif;color:var(--navy);font-size:2rem;margin:0 0 .4rem}
p{max-width:62ch}.muted{color:var(--muted)}
.box{border:1px solid var(--line);border-radius:14px;padding:1.3rem 1.4rem;background:#fff;margin:1.2rem 0}
.ok{border-left:6px solid var(--ok);background:var(--okbg)}.bad{border-left:6px solid var(--bad);background:var(--badbg)}
.ok h2{color:var(--ok)}.bad h2{color:var(--bad)}h2{margin:0 0 .4rem;font-size:1.35rem}
dl{display:grid;grid-template-columns:max-content 1fr;gap:.35rem 1.2rem;margin:.8rem 0 0}dt{font-weight:600;color:var(--muted)}dd{margin:0;word-break:break-word}
code{font-family:ui-monospace,Consolas,monospace;font-size:.9em}
label{display:block;font-weight:600;margin:.2rem 0 .4rem}input[type=file]{margin-bottom:1rem}
button{font:inherit;font-weight:600;background:var(--navy);color:#fff;border:0;border-radius:8px;padding:.7rem 1.2rem;cursor:pointer}
button:hover{background:var(--navy2)}a{color:var(--navy2)}
pre{white-space:pre-wrap;font-size:.8rem;color:var(--muted);max-height:16rem;overflow:auto}
"""
LOGO = ('<svg width="30" height="30" viewBox="0 0 40 40" aria-hidden="true"><polyline points="2,22 11,22 14,15 18,31 22,7 26,26 28,22 31,22" '
        'fill="none" stroke="#fb7185" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/><circle cx="35" cy="22" r="3.2" fill="#fb7185"/></svg>')


def page(title, subtitle, body, status=200):
    doc = (f'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
           f'<title>{html.escape(title)} - PulsePoint Diagnostics</title><style>{CSS}</style></head><body>'
           f'<header><div class="w">{LOGO}<div><strong>PulsePoint Diagnostics</strong><br><span>{html.escape(subtitle)}</span></div></div></header>'
           f'<main class="w">{body}</main></body></html>')
    return Response(doc, status=status, mimetype="text/html")


def e(s):
    return html.escape(str(s))


def cert_facts():
    return {
        "dn": request.headers.get("X-Client-DN", ""),
        "serial": request.headers.get("X-Client-Serial", ""),
        "until": request.headers.get("X-Client-Until", ""),
        "issuer": request.headers.get("X-Client-Issuer", ""),
    }


def cn_of(dn):
    m = re.search(r"CN=([^,/]+)", dn or "")
    return m.group(1) if m else "-"


# ---------------------------------------------------------------- uploads
UPLOAD_SUB = "Branch upload service - upload.pulsepoint.test"


@app.get("/upload")
def upload_form():
    """What a branch PC's browser sees after nginx accepted its certificate."""
    c = cert_facts()
    if request.headers.get("X-Client-Verify") != "SUCCESS" or not BRANCH_CN.search(c["dn"]):
        return page("Upload refused", UPLOAD_SUB,
                    '<div class="box bad"><h2>Upload refused</h2><p>This PC did not present a valid branch certificate.</p></div>', 403)
    m = BRANCH_CN.search(c["dn"])
    body = f"""
<h1>Send specimen forms</h1>
<p class="muted">Only PulsePoint branch PCs can open this page. The server checked this PC's certificate before showing it.</p>
<div class="box ok"><h2>This PC is recognised</h2>
<dl><dt>Branch PC</dt><dd>{e(m.group(1))}</dd><dt>Branch</dt><dd>{e(m.group(2).title())}</dd>
<dt>Certificate serial</dt><dd><code>{e(c['serial'])}</code></dd><dt>Valid until</dt><dd>{e(c['until'])}</dd>
<dt>Issued by</dt><dd>{e(cn_of(c['issuer']))}</dd></dl></div>
<form class="box" method="post" action="/upload" enctype="multipart/form-data">
<label for="file">Specimen form (PDF or text, up to 10 MB)</label>
<input id="file" name="file" type="file" required><br>
<button type="submit">Upload form</button></form>"""
    return page("Send specimen forms", UPLOAD_SUB, body)


@app.post("/upload")
def upload():
    verify = request.headers.get("X-Client-Verify", "")
    c = cert_facts()
    dn, serial = c["dn"], c["serial"]
    if verify != "SUCCESS":
        log("REJECTED", reason=f"client certificate not verified ({verify or 'none'})", dn=dn)
        return jsonify(error="client certificate not verified"), 403
    m = BRANCH_CN.search(dn)
    if not m:
        log("REJECTED", reason="certificate is not a registered branch device", dn=dn, serial=serial)
        return jsonify(error="not a branch device certificate"), 403
    branch_pc, site = m.group(1), m.group(2)
    f = request.files.get("file")
    if f is None or not f.filename:
        log("REJECTED", reason="no file in request", dn=dn)
        return jsonify(error="send the file in a form field called 'file'"), 400

    specimen = "SP-" + uuid.uuid4().hex[:8].upper()
    folder = os.path.join(UPLOAD_ROOT, site)
    os.makedirs(folder, exist_ok=True)
    name = f"{datetime.datetime.now():%Y%m%d-%H%M%S}_{specimen}_{secure_filename(f.filename)}"
    path = os.path.join(folder, name)
    f.save(path)
    size = os.path.getsize(path)
    log("STORED", branch_pc=branch_pc, site=site, serial=serial, specimen=specimen, file=path, bytes=size)
    if wants_html():
        body = f"""
<h1>Form received</h1>
<div class="box ok"><h2>Stored safely</h2>
<dl><dt>Specimen number</dt><dd><strong>{e(specimen)}</strong></dd><dt>File</dt><dd>{e(f.filename)} ({size} bytes)</dd>
<dt>Sent by</dt><dd>{e(branch_pc)}</dd><dt>Certificate serial</dt><dd><code>{e(serial)}</code></dd>
<dt>Stored in</dt><dd><code>{e(path)}</code></dd></dl></div>
<p><a href="/upload">Send another form</a></p>"""
        return page("Form received", UPLOAD_SUB, body, 201)
    return jsonify(status="stored", specimen=specimen, branch=branch_pc, bytes=size), 201


@app.route("/refused", methods=["GET", "POST"])
def refused():
    """nginx sends refused connections here (bad or missing client certificate)."""
    verify = request.headers.get("X-Client-Verify", "NONE")
    kind = request.headers.get("X-Refused", "none")
    if kind == "bad":
        text = f"Upload refused: this PC's certificate is not valid ({verify}). Nothing was stored. Call IT.\n"
        why = verify.split(":", 1)[-1] if verify.startswith("FAILED:") else verify
        plain = {"certificate revoked": "This PC's certificate has been revoked (cancelled) by PulsePoint IT, for example after the PC was reported stolen.",
                 "certificate has expired": "This PC's certificate has expired. IT must issue a new one.",
                 "unable to verify the first certificate": "This certificate was not issued by PulsePoint. It may come from an attacker's own CA."
                 }.get(why, "The certificate could not be checked.")
    else:
        text = "Upload refused: this PC has no branch certificate. Nothing was stored. Call IT.\n"
        why, plain = "no certificate", "This browser did not send any branch certificate, so the server does not know which PC this is."
    if not wants_html():
        return Response(text, status=403, mimetype="text/plain")
    c = cert_facts()
    body = f"""
<h1>Upload refused</h1>
<div class="box bad"><h2>This PC is not allowed to send forms</h2>
<p>{e(plain)}</p>
<dl><dt>Reason from server</dt><dd><code>{e(why)}</code></dd>
<dt>Certificate</dt><dd>{e(cn_of(c['dn']))}</dd><dt>Serial</dt><dd><code>{e(c['serial'] or '-')}</code></dd></dl></div>
<p class="muted">Nothing was stored. The server log keeps this attempt. Call PulsePoint IT.</p>"""
    return page("Upload refused", UPLOAD_SUB, body, 403)


# ---------------------------------------------------------------- report check
CHECK_SUB = "Check a report - portal.pulsepoint.test"


def run_verifier(path):
    try:
        r = subprocess.run(["pp-verify-report", path], capture_output=True, text=True, timeout=90)
        return r.stdout + r.stderr, r.returncode
    except Exception as ex:  # verifier missing or too slow
        return f"verifier error: {ex}", 99


def judge(out, rc):
    # judge only the validator's own words, not our summary line under it
    low = "\n".join(l for l in out.lower().splitlines() if not l.startswith("result:"))
    if "signer info" not in low:
        return "UNSIGNED", "bad", "This file has no PulsePoint signature", "Do not accept it as a PulsePoint report. It is not a signed PDF."
    if rc == 0:
        return "GENUINE", "ok", "This report is genuine", "It was signed by a PulsePoint pathologist and nothing has changed since signing."
    if "cryptographically unsound" in low or ("modif" in low and "not permitted" in low):
        return "CHANGED", "bad", "This copy was changed after signing", "Do not accept it. The content no longer matches the pathologist's signature. Ask for the original from the laboratory."
    if "revoked" in low:
        return "REVOKED", "bad", "The signer's certificate is revoked", "Do not accept it. The pathologist's signing certificate was cancelled by PulsePoint."
    return "NOT TRUSTED", "bad", "This signature cannot be trusted", "Do not accept it. The signature does not lead back to the PulsePoint root certificate."


def result_page(label, out, rc, extra=""):
    signer = re.search(r'Certificate subject: "Common Name: ([^,"]+)', out)
    when = re.search(r"Signing time as reported by signer: (\S+)", out)
    verdict, cls, head, text = judge(out, rc)
    log("REPORT_CHECK", item=label, verdict=verdict, signer=signer.group(1) if signer else "-")
    body = f"""
<h1>Check a report</h1>
<div class="box {cls}"><h2>{e(head)}</h2><p>{e(text)}</p>
<dl><dt>Checked</dt><dd>{e(label)}</dd><dt>Result</dt><dd><strong>{e(verdict)}</strong></dd>
<dt>Signed by</dt><dd>{e(signer.group(1) if signer else '-')}</dd><dt>Signing time</dt><dd>{e(when.group(1) if when else '-')}</dd>
<dt>Trusted root</dt><dd>PulsePoint Root CA R1 only</dd></dl>{extra}</div>
<details class="box"><summary>Technical details (signature validator output)</summary><pre>{e(out[-4000:])}</pre></details>
<p><a href="/verify.html">Check another report</a></p>"""
    return page("Check a report", CHECK_SUB, body, 200)


@app.route("/check", methods=["GET", "POST"])
def check_report():
    rid = (request.values.get("id") or "").strip().upper()
    if rid:   # search by report ID: check the signed original the lab published
        if not REPORT_ID.match(rid):
            return page("Check a report", CHECK_SUB, '<div class="box bad"><h2>That is not a report ID</h2><p>It looks like PP-2026-0412.</p></div>'
                        '<p><a href="/verify.html">Back</a></p>', 400)
        path = os.path.join(REPORTS, rid + ".pdf")
        if not os.path.isfile(path):
            log("REPORT_CHECK", item=rid, verdict="NOT FOUND")
            return page("Check a report", CHECK_SUB, f'<h1>Check a report</h1><div class="box bad"><h2>No report with ID {e(rid)}</h2>'
                        '<p>Check the ID for typing mistakes. If it is correct, call the laboratory before accepting the report.</p></div>'
                        '<p><a href="/verify.html">Back</a></p>', 404)
        out, rc = run_verifier(path)
        extra = f'<p style="margin-top:1rem"><a href="/reports/{e(rid)}.pdf">Download the signed original ({e(rid)}.pdf)</a></p>'
        return result_page(f"Report {rid} (original kept by the laboratory)", out, rc, extra)

    f = request.files.get("report")
    if f is None or not f.filename:
        return page("Check a report", CHECK_SUB, '<div class="box bad"><h2>Nothing to check</h2><p>Type a report ID, or choose the PDF report.</p></div>'
                    '<p><a href="/verify.html">Back</a></p>', 400)
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "report.pdf")
        f.save(p)
        out, rc = run_verifier(p)
    return result_page(f"Uploaded file {f.filename}", out, rc)


@app.get("/reports/<rid>.pdf")
def download_report(rid):
    rid = rid.upper()
    path = os.path.join(REPORTS, rid + ".pdf")
    if not REPORT_ID.match(rid) or not os.path.isfile(path):
        return Response("not found\n", status=404, mimetype="text/plain")
    return send_file(path, mimetype="application/pdf", download_name=rid + ".pdf")


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5001)
