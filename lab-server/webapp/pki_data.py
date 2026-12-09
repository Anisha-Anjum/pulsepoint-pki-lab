"""Read the REAL state of the PulsePoint PKI for the web pages.

Everything here comes from public files the issuing CA publishes on the "USB"
(/transfer/publish): CA certificates, issued certificates, both CRLs and the
CA's audit logs. No private key is ever read. Nothing here is simulated.
"""
import datetime as dt
import glob
import hashlib
import json
import os
import re

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa

PUB = os.environ.get("PP_PUBLISH", "/transfer/publish")
UPLOAD_APP_LOG = os.environ.get("PP_UPLOAD_LOG", "/var/log/pulsepoint/upload-app.log")
NGINX_UPLOAD_LOG = "/var/log/nginx/upload.log"

# Alert thresholds (Key Management Plan): certificates 30/14/7 days, CRLs 4/2 days
CERT_NOTICE, CERT_WARN, CERT_CRIT = 30, 14, 7
CRL_WARN, CRL_CRIT = 4, 2


def now():
    return dt.datetime.now(dt.timezone.utc)


def _load_cert(path):
    with open(path, "rb") as f:
        data = f.read()
    try:
        return x509.load_pem_x509_certificate(data)
    except ValueError:
        return x509.load_der_x509_certificate(data)


def _load_crl(path):
    with open(path, "rb") as f:
        data = f.read()
    try:
        return x509.load_pem_x509_crl(data)
    except ValueError:
        return x509.load_der_x509_crl(data)


def _cn(name):
    attrs = name.get_attributes_for_oid(x509.NameOID.COMMON_NAME)
    return attrs[0].value if attrs else name.rfc4514_string()


def _ou(name):
    attrs = name.get_attributes_for_oid(x509.NameOID.ORGANIZATIONAL_UNIT_NAME)
    return attrs[0].value if attrs else ""


def _key_desc(cert):
    k = cert.public_key()
    if isinstance(k, ec.EllipticCurvePublicKey):
        return f"ECDSA {k.curve.name.replace('secp', 'P-').replace('r1', '')}"
    if isinstance(k, rsa.RSAPublicKey):
        return f"RSA {k.key_size}"
    return type(k).__name__


def _ext(cert, cls):
    try:
        return cert.extensions.get_extension_for_class(cls).value
    except x509.ExtensionNotFound:
        return None


def _profile(cert):
    bc = _ext(cert, x509.BasicConstraints)
    if bc and bc.ca:
        return "Root CA" if cert.issuer == cert.subject else "Issuing CA"
    eku = _ext(cert, x509.ExtendedKeyUsage)
    usages = {u.dotted_string for u in eku} if eku else set()
    if x509.ExtendedKeyUsageOID.SERVER_AUTH.dotted_string in usages:
        return "TLS server"
    if x509.ExtendedKeyUsageOID.CLIENT_AUTH.dotted_string in usages:
        return "Branch device (mTLS)"
    return "Report signer"


def crl_info(name):
    """name: 'issuing-ca' or 'root-ca'"""
    path = os.path.join(PUB, f"{name}.crl")
    if not os.path.isfile(path):
        return None
    crl = _load_crl(path)
    nu = crl.next_update_utc if hasattr(crl, "next_update_utc") else crl.next_update.replace(tzinfo=dt.timezone.utc)
    lu = crl.last_update_utc if hasattr(crl, "last_update_utc") else crl.last_update.replace(tzinfo=dt.timezone.utc)
    days = (nu - now()).total_seconds() / 86400
    level = "CRITICAL" if days <= CRL_CRIT else "WARNING" if days <= CRL_WARN else "OK"
    revoked = []
    for r in crl:
        rd = r.revocation_date_utc if hasattr(r, "revocation_date_utc") else r.revocation_date.replace(tzinfo=dt.timezone.utc)
        reason = "unspecified"
        try:
            reason = r.extensions.get_extension_for_class(x509.CRLReason).value.reason.name
        except x509.ExtensionNotFound:
            pass
        revoked.append({"serial": f"{r.serial_number:X}", "date": rd, "reason": reason})
    return {"name": name, "issuer": _cn(crl.issuer), "this_update": lu, "next_update": nu,
            "days_left": days, "level": level, "revoked": revoked,
            "url": f"http://crl.pulsepoint.test/{name}.crl"}


def _cert_row(path, revoked_serials):
    c = _load_cert(path)
    nb = c.not_valid_before_utc if hasattr(c, "not_valid_before_utc") else c.not_valid_before.replace(tzinfo=dt.timezone.utc)
    na = c.not_valid_after_utc if hasattr(c, "not_valid_after_utc") else c.not_valid_after.replace(tzinfo=dt.timezone.utc)
    serial = f"{c.serial_number:X}"
    days = (na - now()).total_seconds() / 86400
    if serial in revoked_serials:
        status, level = "REVOKED", "revoked"
    elif days < 0:
        status, level = "EXPIRED", "expired"
    elif days <= CERT_CRIT:
        status, level = "VALID", "critical"
    elif days <= CERT_WARN:
        status, level = "VALID", "warning"
    elif days <= CERT_NOTICE:
        status, level = "VALID", "notice"
    else:
        status, level = "VALID", "ok"
    san = _ext(c, x509.SubjectAlternativeName)
    names = []
    if san:
        names = [str(v) for v in san.get_values_for_type(x509.DNSName)] + san.get_values_for_type(x509.RFC822Name)
    bc = _ext(c, x509.BasicConstraints)
    nc = _ext(c, x509.NameConstraints)
    return {
        "file": os.path.basename(path), "cn": _cn(c.subject), "ou": _ou(c.subject),
        "issuer": _cn(c.issuer), "serial": serial, "not_before": nb, "not_after": na,
        "days_left": days, "status": status, "level": level, "profile": _profile(c),
        "key": _key_desc(c), "sig": c.signature_hash_algorithm.name.upper() if c.signature_hash_algorithm else "",
        "sha256": c.fingerprint(hashes.SHA256()).hex(":").upper(),
        "names": names,
        "pathlen": (bc.path_length if bc and bc.ca else None),
        "permitted": [str(n.value) for n in (nc.permitted_subtrees or [])] if nc else [],
    }


def inventory():
    """All certificates the PKI has published, with live status from the CRLs."""
    crls = [x for x in (crl_info("issuing-ca"), crl_info("root-ca")) if x]
    revoked = {r["serial"] for c in crls for r in c["revoked"]}
    rows = []
    for p in [os.path.join(PUB, "root-ca.crt"), os.path.join(PUB, "issuing-ca.crt")]:
        if os.path.isfile(p):
            rows.append(_cert_row(p, revoked))
    for p in sorted(glob.glob(os.path.join(PUB, "issued", "*.crt"))):
        rows.append(_cert_row(p, revoked))
    return rows, crls


def find_cert_by_serial(serial):
    rows, _ = inventory()
    for r in rows:
        if r["serial"] == serial.upper():
            return r
    return None


def _read_lines(path, limit=400):
    try:
        with open(path, errors="replace") as f:
            return f.read().splitlines()[-limit:]
    except OSError:
        return []


def issuance_log():
    out = []
    for l in _read_lines(os.path.join(PUB, "logs", "issuance.log")):
        p = l.split("|")
        if len(p) >= 10:
            out.append({"time": p[0], "req": p[1], "serial": p[2], "type": p[3], "cn": p[4],
                        "name": p[5], "until": p[6], "requester": p[8].replace("requester=", ""),
                        "approvers": p[9].replace("approvers=", "")})
    return out


def revocation_log():
    out = []
    for l in _read_lines(os.path.join(PUB, "logs", "revocation.log")):
        p = l.split("|")
        if len(p) >= 7:
            out.append({"time": p[0], "req": p[1], "serial": p[2], "reason": p[3], "subject": p[4],
                        "requester": p[5].replace("requester=", ""), "approvers": p[6].replace("approvers=", "")})
    return out


def alerts_log():
    out = []
    for l in _read_lines(os.path.join(PUB, "logs", "alerts.log")):
        m = re.match(r"(\S+)\s+ALERT\s+(.*)", l)
        if m:
            text = m.group(2)
            kind = ("AI / social engineering" if "call-back" in text or "AI" in text else
                     "Dual approval" if "approver" in text else
                     "Out of policy" if "OUT-OF-POLICY" in text else
                     "Expiry" if "EXPIR" in text else "Policy")
            out.append({"time": m.group(1), "text": text, "kind": kind})
    return out


def audit_out_of_policy(rows):
    """Certificates that exist but are not in the approved issuance log (TC-16)."""
    logged = {e["serial"] for e in issuance_log()}
    if not logged:
        return []
    return [r for r in rows if r["profile"] not in ("Root CA", "Issuing CA") and r["serial"] not in logged]


def upload_events(site=None, limit=60):
    ev = []
    for l in _read_lines(UPLOAD_APP_LOG, 1000):
        try:
            j = json.loads(l)
        except ValueError:
            continue
        if j.get("event") not in ("STORED", "REJECTED"):
            continue
        if site and j.get("site") != site and site not in (j.get("dn") or ""):
            continue
        ev.append(j)
    return list(reversed(ev))[:limit]


def mtls_log(limit=40):
    """nginx view of every connection to the upload service, with the TLS verdict."""
    out = []
    for l in _read_lines(NGINX_UPLOAD_LOG, 500):
        m = re.match(r'(\S+) client=(\S+) status=(\d+) verify="([^"]*)" dn="([^"]*)" serial=(\S*) proto=(\S+) cipher=(\S+)', l)
        if m:
            out.append({"time": m.group(1), "client": m.group(2), "status": m.group(3), "verify": m.group(4),
                        "cn": (re.search(r"CN=([^,]+)", m.group(5)) or [None, "-"])[1], "serial": m.group(6),
                        "proto": m.group(7), "cipher": m.group(8)})
    return list(reversed(out))[:limit]


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(65536), b""):
            h.update(b)
    return h.hexdigest()
