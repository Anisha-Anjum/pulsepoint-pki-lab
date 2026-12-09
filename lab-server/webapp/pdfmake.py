"""Make an UNSIGNED PulsePoint report PDF (synthetic data).

The web app makes the PDF when a technician enters results. The PDF is then
signed on the pathologist's own workstation (pathologist container), where the
signing key lives; the web server never holds that key.
Written uncompressed so the tamper test can edit a word after signing.
"""
from reportlab.lib.pagesizes import A4
from reportlab.pdfgen import canvas


def make_report(path, r):
    """r: dict with id, patient, patient_code, doctor, branch, collected, test, category, results [(name, value, ref)]"""
    c = canvas.Canvas(path, pagesize=A4, pageCompression=0)
    c.setTitle(f"PulsePoint report {r['id']}")
    c.setAuthor("PulsePoint Diagnostics Ltd (LAB DEMO)")
    w, h = A4
    c.setFillColorRGB(0.09, 0.15, 0.33)
    c.rect(0, h - 70, w, 70, fill=1, stroke=0)
    c.setFillColorRGB(1, 1, 1)
    c.setFont("Helvetica-Bold", 18)
    c.drawString(40, h - 45, "PulsePoint Diagnostics Ltd.  (LAB DEMO - SYNTHETIC DATA)")
    c.setFillColorRGB(0, 0, 0)
    c.setFont("Helvetica", 11)
    y = h - 110
    for line in [f"Report ID: {r['id']}          Collected: {r['collected']}, {r['branch']} branch",
                 f"Patient: {r['patient']} ({r['patient_code']})   Referred by: {r['doctor']}"]:
        c.drawString(40, y, line)
        y -= 18
    y -= 10
    c.setFont("Helvetica-Bold", 13)
    c.drawString(40, y, f"{r['test']}  ({r['category']})")
    y -= 26
    c.setFont("Helvetica-Bold", 10)
    c.drawString(40, y, "Test")
    c.drawString(260, y, "Result")
    c.drawString(400, y, "Reference")
    y -= 6
    c.line(40, y, w - 40, y)
    y -= 16
    for name, value, ref in r["results"]:
        c.setFont("Helvetica", 11)
        c.drawString(40, y, name)
        c.setFont("Helvetica-Bold", 11)
        c.drawString(260, y, value)
        c.setFont("Helvetica", 11)
        c.drawString(400, y, ref)
        y -= 20
    y -= 20
    c.setFont("Helvetica", 11)
    c.drawString(40, y, f"Entered by: {r.get('technician', '-')}   Clinically approved by: {r.get('approved_by') or 'pending'}")
    y -= 18
    c.drawString(40, y, "Digitally signed by the pathologist (PAdES). An unsigned copy is NOT a valid report.")
    y -= 18
    c.setFont("Helvetica-Oblique", 9)
    c.drawString(40, y, "Check this report: https://portal.pulsepoint.test/verify  (enter the report ID or upload this PDF)")
    c.showPage()
    c.save()
