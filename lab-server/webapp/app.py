#!/usr/bin/env python3
"""PulsePoint Trust - the lab's web portal (https://portal.pulsepoint.test).

Runs on lab-server behind nginx (TLS 1.3, HSTS), listening only on 127.0.0.1:5002.
Everything shown about certificates, CRLs, uploads and signatures is read from
the real lab (see pki_data.py); patients and results are synthetic.

Security controls in this app (report section "Security design"):
  * passwords stored as salted scrypt/PBKDF2 hashes (werkzeug), never in clear
  * 5 wrong passwords -> account locked for 5 minutes; every attempt is audited
  * session cookie: Secure, HttpOnly, SameSite=Strict, 30-minute lifetime
  * CSRF token on every form; role-based access on every private page
  * a report PDF is only given to its patient, the referring doctor or lab staff;
    the public check page shows the verdict and initials only
  * the pathologist's signing key never touches this server: reports are signed
    on the pathologist workstation and only the signed PDF comes back
"""
import datetime as dt
import functools
import json
import os
import re
import secrets
import sqlite3
import subprocess
import tempfile

from flask import (Flask, abort, flash, g, redirect, render_template, request,
                   send_file, session, url_for)
from werkzeug.security import check_password_hash, generate_password_hash

import pki_data
from evidence import TESTS
from pdfmake import make_report

DATA = os.environ.get("PP_WEB_DATA", "/srv/uploads/webapp")
PENDING = os.path.join(DATA, "pending")
REPORTS = os.environ.get("PP_REPORTS", "/srv/uploads/published-reports")
DEMO = os.environ.get("PP_DEMO_LOGINS", "1") == "1"
REPORT_ID = re.compile(r"^PP-\d{4}-\d{4}$")
os.makedirs(PENDING, exist_ok=True)
os.makedirs(REPORTS, exist_ok=True)

app = Flask(__name__)


def _secret():
    p = os.path.join(DATA, "secret.key")
    if not os.path.exists(p):
        with open(p, "w") as f:
            f.write(secrets.token_hex(32))
        os.chmod(p, 0o600)
    return open(p).read().strip()


app.config.update(
    SECRET_KEY=_secret(),
    SESSION_COOKIE_SECURE=True,
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Strict",
    SESSION_COOKIE_NAME="pp_session",
    PERMANENT_SESSION_LIFETIME=dt.timedelta(minutes=30),
    MAX_CONTENT_LENGTH=10 * 1024 * 1024,
)

ROLES = {
    "patient": "Patient",
    "doctor": "Referring doctor",
    "technician": "Lab technician",
    "pathologist": "Pathologist",
    "branch": "Branch staff",
    "admin": "IT security (PKI admin)",
}
HOME_OF = {"patient": "patient_home", "doctor": "doctor_home", "technician": "technician_home",
           "pathologist": "pathologist_home", "branch": "branch_home", "admin": "admin_home"}

# ---------------------------------------------------------------- database
SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY, email TEXT UNIQUE NOT NULL, name TEXT NOT NULL, role TEXT NOT NULL,
  branch TEXT, patient_code TEXT, pw_hash TEXT NOT NULL, failed INTEGER DEFAULT 0, locked_until TEXT);
CREATE TABLE IF NOT EXISTS patients (
  code TEXT PRIMARY KEY, name TEXT NOT NULL, dob TEXT NOT NULL, sex TEXT, phone TEXT, doctor_email TEXT);
CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY, patient_code TEXT NOT NULL, test TEXT NOT NULL, category TEXT NOT NULL,
  results TEXT NOT NULL, branch TEXT NOT NULL, collected TEXT NOT NULL, technician TEXT,
  approved_by TEXT, approved_at TEXT, created TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS audit (
  id INTEGER PRIMARY KEY, time TEXT NOT NULL, actor TEXT, action TEXT NOT NULL, detail TEXT, ip TEXT);
"""

CATALOG = [
    # test, category, tube colour, [(name, unit, reference)]
    ("Dengue NS1 antigen", "Serology", "red", [("Dengue NS1 antigen", "", "Negative")]),
    ("Complete Blood Count", "Haematology", "lavender",
     [("Haemoglobin", "g/dL", "13.0-17.0"), ("White cells", "/uL", "4,000-11,000"), ("Platelets", "/uL", "150,000-450,000")]),
    ("Fasting blood sugar", "Biochemistry", "grey", [("Glucose (fasting)", "mmol/L", "3.9-5.5")]),
    ("Lipid profile", "Biochemistry", "gold",
     [("Total cholesterol", "mg/dL", "< 200"), ("LDL", "mg/dL", "< 130"), ("HDL", "mg/dL", "> 40")]),
]
CAT = {t[0]: t for t in CATALOG}


def db():
    if "db" not in g:
        g.db = sqlite3.connect(os.path.join(DATA, "pulsepoint.db"))
        g.db.row_factory = sqlite3.Row
    return g.db


@app.teardown_appcontext
def _close(_):
    d = g.pop("db", None)
    if d is not None:
        d.close()


def seed():
    con = sqlite3.connect(os.path.join(DATA, "pulsepoint.db"))
    con.row_factory = sqlite3.Row
    con.executescript(SCHEMA)
    if con.execute("SELECT COUNT(*) FROM users").fetchone()[0] == 0:
        users = [
            ("nusrat.jahan@pulsepoint.test", "Nusrat Jahan", "patient", None, "P-1001", "Patient@123"),
            ("tanvir.ahmed@pulsepoint.test", "Tanvir Ahmed", "patient", None, "P-1002", "Patient@123"),
            ("dr.kamal.hossain@pulsepoint.test", "Dr Kamal Hossain", "doctor", None, None, "Doctor@123"),
            ("tech.rina@pulsepoint.test", "Rina Akter (technician)", "technician", "Central", None, "Tech@123"),
            ("dr.farhana.rahman@pulsepoint.test", "Dr Farhana Rahman", "pathologist", "Central", None, "Patho@123"),
            ("mirpur.staff@pulsepoint.test", "Sabbir (Mirpur front desk)", "branch", "mirpur", None, "Branch@123"),
            ("uttara.staff@pulsepoint.test", "Mitu (Uttara front desk)", "branch", "uttara", None, "Branch@123"),
            ("it.admin@pulsepoint.test", "IT Officer 1", "admin", None, None, "Admin@123"),
        ]
        for e, n, r, b, p, pw in users:
            con.execute("INSERT INTO users(email,name,role,branch,patient_code,pw_hash) VALUES(?,?,?,?,?,?)",
                        (e, n, r, b, p, generate_password_hash(pw)))
        con.executemany("INSERT INTO patients VALUES(?,?,?,?,?,?)", [
            ("P-1001", "Nusrat Jahan", "1998-04-12", "F", "01700-000001", "dr.kamal.hossain@pulsepoint.test"),
            ("P-1002", "Tanvir Ahmed", "1990-11-02", "M", "01700-000002", "dr.kamal.hossain@pulsepoint.test"),
            ("P-1003", "Begum Rokeya", "1975-06-30", "F", "01700-000003", "dr.kamal.hossain@pulsepoint.test"),
        ])
        now = dt.datetime.now().isoformat(timespec="minutes")
        con.execute("INSERT INTO reports VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                    ("PP-2026-0412", "P-1001", "Dengue NS1 antigen", "Serology",
                     json.dumps([["Dengue NS1 antigen", "NEGATIVE", "Negative"]]), "Mirpur", "03 Dec 2026",
                     "Rina Akter (technician)", "Dr Farhana Rahman", now, now))
        con.execute("INSERT INTO reports VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                    ("PP-2026-0413", "P-1002", "Complete Blood Count", "Haematology",
                     json.dumps([["Haemoglobin", "14.1 g/dL", "13.0-17.0"], ["White cells", "6,800 /uL", "4,000-11,000"],
                                 ["Platelets", "245,000 /uL", "150,000-450,000"]]), "Uttara", "05 Dec 2026",
                     "Rina Akter (technician)", None, None, now))
        make_report(os.path.join(PENDING, "PP-2026-0413.pdf"), report_dict(con.execute(
            "SELECT * FROM reports WHERE id='PP-2026-0413'").fetchone(), con))
    con.commit()
    con.close()


def audit(action, detail="", actor=None):
    actor = actor or (session.get("email") if session else None) or "anonymous"
    db().execute("INSERT INTO audit(time,actor,action,detail,ip) VALUES(?,?,?,?,?)",
                 (dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"), actor, action, detail,
                  request.headers.get("X-Real-IP", request.remote_addr)))
    db().commit()


# ---------------------------------------------------------------- reports
def report_dict(row, con=None):
    con = con or db()
    p = con.execute("SELECT * FROM patients WHERE code=?", (row["patient_code"],)).fetchone()
    doc = con.execute("SELECT name FROM users WHERE email=?", (p["doctor_email"],)).fetchone() if p else None
    return {"id": row["id"], "patient": p["name"] if p else "?", "patient_code": row["patient_code"],
            "doctor": doc["name"] if doc else "-", "branch": row["branch"], "collected": row["collected"],
            "test": row["test"], "category": row["category"], "results": json.loads(row["results"]),
            "technician": row["technician"], "approved_by": row["approved_by"], "approved_at": row["approved_at"],
            "created": row["created"], "tube": CAT.get(row["test"], (0, 0, "grey"))[2]}


def report_state(r):
    signed = os.path.join(REPORTS, r["id"] + ".pdf")
    if os.path.isfile(signed):
        r["status"] = "signed"
        r["signed_at"] = dt.datetime.fromtimestamp(os.path.getmtime(signed)).strftime("%d %b %Y, %H:%M")
    elif r["approved_by"]:
        r["status"] = "approved"
    else:
        r["status"] = "pending"
    return r


def reports_where(sql="1=1", args=()):
    rows = db().execute(f"SELECT * FROM reports WHERE {sql} ORDER BY id DESC", args).fetchall()
    return [report_state(report_dict(x)) for x in rows]


def may_see(r, user):
    if user["role"] in ("technician", "pathologist", "admin"):
        return True
    if user["role"] == "patient":
        return user["patient_code"] == r["patient_code"]
    if user["role"] == "doctor":
        p = db().execute("SELECT doctor_email FROM patients WHERE code=?", (r["patient_code"],)).fetchone()
        return p is not None and p["doctor_email"] == user["email"]
    return False


def run_verifier(path):
    try:
        r = subprocess.run(["pp-verify-report", path], capture_output=True, text=True, timeout=90)
        return r.stdout + r.stderr, r.returncode
    except Exception as ex:
        return f"verifier error: {ex}", 99


def judge(out, rc):
    low = "\n".join(l for l in out.lower().splitlines() if not l.startswith("result:"))
    signer = re.search(r'Certificate subject: "Common Name: ([^,"]+)', out)
    when = re.search(r"Signing time as reported by signer: (\S+)", out)
    res = {"signer": signer.group(1) if signer else "-", "when": when.group(1) if when else "-",
           "sha": None, "output": out[-4000:]}
    if "signer info" not in low:
        res.update(verdict="UNSIGNED", ok=False, head="This file has no PulsePoint signature",
                   text="Do not accept it as a PulsePoint report. It is not a signed PDF.")
    elif rc == 0:
        res.update(verdict="GENUINE", ok=True, head="This report is genuine",
                   text="Signed by a PulsePoint pathologist, the certificate chain leads to the PulsePoint Root CA, "
                        "the signer is not revoked, and not one byte changed after signing.")
    elif "cryptographically unsound" in low or ("modif" in low and "not permitted" in low):
        res.update(verdict="TAMPERED", ok=False, head="This copy was changed after signing",
                   text="Do not accept it. The content no longer matches the pathologist's signature.")
    elif "revoked" in low:
        res.update(verdict="REVOKED SIGNER", ok=False, head="The signer's certificate is revoked",
                   text="Do not accept it. The pathologist's signing certificate was cancelled by PulsePoint.")
    else:
        res.update(verdict="NOT TRUSTED", ok=False, head="This signature cannot be trusted",
                   text="Do not accept it. The signature does not lead back to the PulsePoint Root CA.")
    return res


def initials(name):
    return ". ".join(w[0] for w in name.split() if w) + "."


# ---------------------------------------------------------------- auth helpers
def current_user():
    if "uid" not in session:
        return None
    if "user" not in g:
        g.user = db().execute("SELECT * FROM users WHERE id=?", (session["uid"],)).fetchone()
    return g.user


def login_required(*roles):
    def deco(fn):
        @functools.wraps(fn)
        def wrapper(*a, **kw):
            u = current_user()
            if u is None:
                flash("Please sign in first.", "info")
                return redirect(url_for("login", next=request.path))
            if roles and u["role"] not in roles:
                audit("ACCESS_DENIED", request.path)
                abort(403)
            return fn(*a, **kw)
        return wrapper
    return deco


@app.before_request
def _csrf():
    if "csrf" not in session:
        session["csrf"] = secrets.token_urlsafe(24)
    if request.method == "POST" and request.form.get("csrf") != session.get("csrf"):
        abort(400, "Form expired or forged (CSRF check failed). Reload the page and try again.")


@app.context_processor
def _inject():
    return {"me": current_user(), "csrf": session.get("csrf", ""), "ROLES": ROLES, "DEMO": DEMO,
            "now": dt.datetime.now()}


@app.after_request
def _headers(resp):
    resp.headers.setdefault("Content-Security-Policy",
                            "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; "
                            "frame-ancestors 'none'; form-action 'self'")
    resp.headers.setdefault("X-Frame-Options", "DENY")
    resp.headers.setdefault("Referrer-Policy", "no-referrer")
    if current_user():
        resp.headers["Cache-Control"] = "no-store"
    return resp


def _do_login(u):
    session.clear()
    session["csrf"] = secrets.token_urlsafe(24)
    session["uid"] = u["id"]
    session["email"] = u["email"]
    session.permanent = True
    db().execute("UPDATE users SET failed=0, locked_until=NULL WHERE id=?", (u["id"],))
    db().commit()
    audit("LOGIN_OK", ROLES[u["role"]], u["email"])


# ---------------------------------------------------------------- public pages
@app.get("/")
def home():
    return render_template("home.html")


@app.get("/about")
def about():
    return render_template("about.html")


@app.get("/services")
def services():
    return render_template("services.html", catalog=CATALOG)


@app.get("/branches")
def branches():
    return render_template("branches.html")


@app.get("/contact")
def contact():
    return render_template("contact.html")


@app.route("/verify", methods=["GET", "POST"])
def verify():
    rid = (request.values.get("id") or "").strip().upper()
    result = None
    if rid:
        if not REPORT_ID.match(rid):
            result = {"error": "That is not a report ID. It looks like PP-2026-0412."}
        else:
            row = db().execute("SELECT * FROM reports WHERE id=?", (rid,)).fetchone()
            path = os.path.join(REPORTS, rid + ".pdf")
            if row is None:
                result = {"error": f"No report with ID {rid}. Check for typing mistakes, or call the laboratory."}
            elif not os.path.isfile(path):
                result = {"error": f"Report {rid} exists but is NOT signed yet, so it is not a valid report."}
            else:
                out, rc = run_verifier(path)
                result = judge(out, rc)
                r = report_dict(row)
                result.update(id=rid, test=r["test"], patient=initials(r["patient"]), branch=r["branch"],
                              collected=r["collected"], source="the original kept by the laboratory",
                              sha=pki_data.sha256_file(path))
            audit("VERIFY_ID", f"{rid}: {result.get('verdict', result.get('error'))}")
    elif request.method == "POST":
        f = request.files.get("report")
        if f is None or not f.filename:
            result = {"error": "Choose the PDF file first."}
        else:
            with tempfile.TemporaryDirectory() as d:
                p = os.path.join(d, "report.pdf")
                f.save(p)
                out, rc = run_verifier(p)
                result = judge(out, rc)
                result.update(source=f"uploaded file {f.filename}", sha=pki_data.sha256_file(p))
            m = re.search(r"PP-\d{4}-\d{4}", out)
            result["id"] = m.group(0) if m else "-"
            audit("VERIFY_FILE", f"{f.filename}: {result['verdict']}")
    return render_template("verify.html", result=result, rid=rid)


@app.get("/trust")
def trust():
    rows, crls = pki_data.inventory()
    cas = [r for r in rows if r["profile"] in ("Root CA", "Issuing CA")]
    return render_template("trust.html", cas=cas, crls=crls)


@app.get("/trust/<name>")
def trust_file(name):
    allowed = {"root-ca.crt", "issuing-ca.crt", "root-ca.crl", "issuing-ca.crl", "ca-chain.crt"}
    if name not in allowed:
        abort(404)
    return send_file(os.path.join(pki_data.PUB, name), as_attachment=True, download_name=name)


@app.get("/project-report")
def project_report():
    return render_template("project_report.html")


@app.get("/evidence")
def evidence():
    from evidence import ITEMS
    have = set(os.listdir(os.path.join(app.static_folder, "evidence"))) if os.path.isdir(
        os.path.join(app.static_folder, "evidence")) else set()
    return render_template("evidence.html", items=ITEMS, have=have)


# ---------------------------------------------------------------- sign in / out / register
PERSONA = {"patient": "nusrat.jahan@pulsepoint.test", "doctor": "dr.kamal.hossain@pulsepoint.test",
           "technician": "tech.rina@pulsepoint.test", "pathologist": "dr.farhana.rahman@pulsepoint.test",
           "branch": "mirpur.staff@pulsepoint.test", "admin": "it.admin@pulsepoint.test"}


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        email = request.form.get("email", "").strip().lower()
        pw = request.form.get("password", "")
        u = db().execute("SELECT * FROM users WHERE email=?", (email,)).fetchone()
        nowu = dt.datetime.now(dt.timezone.utc)
        if u and u["locked_until"] and dt.datetime.fromisoformat(u["locked_until"]) > nowu:
            audit("LOGIN_LOCKED", email, email)
            flash("Too many wrong passwords. This account is locked for 5 minutes.", "error")
        elif u and check_password_hash(u["pw_hash"], pw):
            _do_login(u)
            return redirect(request.args.get("next") if (request.args.get("next") or "").startswith("/")
                            else url_for(HOME_OF[u["role"]]))
        else:
            if u:
                failed = u["failed"] + 1
                lock = (nowu + dt.timedelta(minutes=5)).isoformat() if failed >= 5 else None
                db().execute("UPDATE users SET failed=?, locked_until=? WHERE id=?", (0 if lock else failed, lock, u["id"]))
                db().commit()
            audit("LOGIN_FAILED", email, email)
            flash("Wrong email or password.", "error")
    return render_template("login.html", personas=PERSONA)


@app.post("/login/demo/<role>")
def login_demo(role):
    if not DEMO or role not in PERSONA:
        abort(404)
    u = db().execute("SELECT * FROM users WHERE email=?", (PERSONA[role],)).fetchone()
    _do_login(u)
    return redirect(url_for(HOME_OF[u["role"]]))


@app.post("/logout")
def logout():
    if current_user():
        audit("LOGOUT")
    session.clear()
    flash("You are signed out.", "info")
    return redirect(url_for("home"))


@app.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        code = request.form.get("code", "").strip().upper()
        dob = request.form.get("dob", "").strip()
        email = request.form.get("email", "").strip().lower()
        pw = request.form.get("password", "")
        p = db().execute("SELECT * FROM patients WHERE code=? AND dob=?", (code, dob)).fetchone()
        if not p:
            flash("Patient ID and date of birth do not match our records.", "error")
        elif not re.match(r"^[^@\s]+@[^@\s]+\.[^@\s]+$", email):
            flash("Enter a valid email address.", "error")
        elif len(pw) < 10 or not re.search(r"\d", pw) or not re.search(r"[A-Za-z]", pw):
            flash("Password: at least 10 characters, with letters and numbers.", "error")
        elif db().execute("SELECT 1 FROM users WHERE email=? OR patient_code=?", (email, code)).fetchone():
            flash("An account already exists for this email or patient.", "error")
        else:
            db().execute("INSERT INTO users(email,name,role,patient_code,pw_hash) VALUES(?,?,?,?,?)",
                         (email, p["name"], "patient", code, generate_password_hash(pw)))
            db().commit()
            audit("REGISTER", code, email)
            flash("Account created. Sign in now.", "ok")
            return redirect(url_for("login"))
    return render_template("register.html")


@app.get("/dashboard")
@login_required()
def dashboard():
    return redirect(url_for(HOME_OF[current_user()["role"]]))


# ---------------------------------------------------------------- role pages
@app.get("/patient")
@login_required("patient")
def patient_home():
    return render_template("patient.html", reports=reports_where("patient_code=?", (current_user()["patient_code"],)))


@app.get("/doctor")
@login_required("doctor")
def doctor_home():
    q = (request.args.get("q") or "").strip()
    codes = [r["code"] for r in db().execute("SELECT code FROM patients WHERE doctor_email=?", (current_user()["email"],))]
    reps = [r for r in reports_where() if r["patient_code"] in codes]
    if q:
        reps = [r for r in reps if q.lower() in (r["patient"] + r["id"] + r["test"]).lower()]
    return render_template("doctor.html", reports=reps, q=q)


@app.route("/technician", methods=["GET", "POST"])
@login_required("technician")
def technician_home():
    if request.method == "POST":
        code = request.form.get("patient")
        test = request.form.get("test")
        branch = request.form.get("branch")
        if test not in CAT or branch not in ("Mirpur", "Uttara", "Dhanmondi", "Central"):
            abort(400)
        p = db().execute("SELECT * FROM patients WHERE code=?", (code,)).fetchone()
        if not p:
            abort(400)
        results = []
        for i, (name, unit, ref) in enumerate(CAT[test][3]):
            v = request.form.get(f"v{i}", "").strip()[:40]
            if not v:
                flash(f"Enter a value for {name}.", "error")
                return redirect(url_for("technician_home"))
            results.append([name, f"{v} {unit}".strip().upper() if not unit else f"{v} {unit}", ref])
        last = db().execute("SELECT id FROM reports ORDER BY id DESC LIMIT 1").fetchone()
        n = int(last["id"][-4:]) + 1 if last else 400
        rid = f"PP-2026-{n:04d}"
        now = dt.datetime.now().isoformat(timespec="minutes")
        db().execute("INSERT INTO reports VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                     (rid, code, test, CAT[test][1], json.dumps(results), branch,
                      dt.date.today().strftime("%d %b %Y"), current_user()["name"], None, None, now))
        db().commit()
        make_report(os.path.join(PENDING, rid + ".pdf"),
                    report_dict(db().execute("SELECT * FROM reports WHERE id=?", (rid,)).fetchone()))
        audit("REPORT_CREATED", f"{rid} {test} for {code}")
        flash(f"Report {rid} saved. It now waits for the pathologist.", "ok")
        return redirect(url_for("technician_home"))
    patients = db().execute("SELECT * FROM patients ORDER BY code").fetchall()
    return render_template("technician.html", reports=reports_where(), patients=patients, catalog=CATALOG)


@app.get("/pathologist")
@login_required("pathologist")
def pathologist_home():
    rows, _ = pki_data.inventory()
    mine = [r for r in rows if r["profile"] == "Report signer"]
    return render_template("pathologist.html", reports=reports_where(), certs=mine)


@app.post("/pathologist/approve/<rid>")
@login_required("pathologist")
def pathologist_approve(rid):
    row = db().execute("SELECT * FROM reports WHERE id=?", (rid,)).fetchone()
    if not row:
        abort(404)
    db().execute("UPDATE reports SET approved_by=?, approved_at=? WHERE id=?",
                 (current_user()["name"], dt.datetime.now().isoformat(timespec="minutes"), rid))
    db().commit()
    make_report(os.path.join(PENDING, rid + ".pdf"),
                report_dict(db().execute("SELECT * FROM reports WHERE id=?", (rid,)).fetchone()))
    audit("REPORT_APPROVED", rid)
    flash(f"{rid} approved. Now sign it on your workstation (setup-lab.ps1 -Do sign).", "ok")
    return redirect(url_for("pathologist_home"))


@app.get("/branch")
@login_required("branch")
def branch_home():
    site = current_user()["branch"]
    rows, _ = pki_data.inventory()
    pcs = [r for r in rows if r["profile"] == "Branch device (mTLS)" and f"-{site}-" in r["cn"]]
    return render_template("branch.html", site=site, events=pki_data.upload_events(site), pcs=pcs,
                           tls=[e for e in pki_data.mtls_log(200) if f"-{site}-" in e["cn"] or e["cn"] == "-"][:25])


@app.get("/admin")
@login_required("admin")
def admin_home():
    rows, crls = pki_data.inventory()
    return render_template("admin.html", rows=rows, crls=crls,
                           issued=pki_data.issuance_log(), revoked=pki_data.revocation_log(),
                           alerts=pki_data.alerts_log(), oop=pki_data.audit_out_of_policy(rows),
                           uploads=pki_data.upload_events(None, 30), tls=pki_data.mtls_log(30),
                           audit=db().execute("SELECT * FROM audit ORDER BY id DESC LIMIT 40").fetchall(),
                           reports=reports_where(), tests=TESTS)


# ---------------------------------------------------------------- report files
@app.get("/report/<rid>.pdf")
@login_required()
def report_pdf(rid):
    rid = rid.upper()
    if not REPORT_ID.match(rid):
        abort(404)
    row = db().execute("SELECT * FROM reports WHERE id=?", (rid,)).fetchone()
    if row is None:
        abort(404)
    r = report_state(report_dict(row))
    u = current_user()
    if not may_see(r, u):
        audit("ACCESS_DENIED", f"report {rid}")
        abort(403)
    if r["status"] == "signed":
        path = os.path.join(REPORTS, rid + ".pdf")
    elif u["role"] in ("technician", "pathologist", "admin"):
        path = os.path.join(PENDING, rid + ".pdf")   # staff may preview the unsigned draft
    else:
        abort(404)
    audit("REPORT_DOWNLOAD", rid)
    return send_file(path, mimetype="application/pdf", download_name=rid + (".pdf" if r["status"] == "signed" else "-UNSIGNED-DRAFT.pdf"))


@app.errorhandler(403)
def _403(e):
    return render_template("message.html", title="Not allowed",
                           text="Your account is not allowed to open this page. The attempt was logged."), 403


@app.errorhandler(404)
def _404(e):
    return render_template("message.html", title="Not found", text="There is no such page or report."), 404


@app.errorhandler(400)
def _400(e):
    return render_template("message.html", title="Request refused", text=getattr(e, "description", "Bad request")), 400


@app.template_filter("d")
def _fmt_date(v):
    return v.strftime("%d %b %Y") if hasattr(v, "strftime") else v


seed()

if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5002)
