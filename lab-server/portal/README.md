# PulsePoint patient portal (HTML + CSS)

Plain HTML/CSS front-end for `portal.pulsepoint.test`. No framework, no web fonts (the lab network has no internet).

| File | Page |
|---|---|
| `index.html` | Home: sample signed report with its chain of trust, how doctors check a report, branches |
| `signin.html` | Patient sign-in + "is this really PulsePoint?" padlock advice |
| `reports.html` | Patient's report list; colour = blood-tube cap (lavender CBC, gold chemistry, red infection, grey glucose) |
| `verify.html` | Doctors/employers enter a report ID. Demo IDs: `PP-2026-0412` (genuine), `PP-2026-0499` (edited copy) |
| `style.css` | All styling. Colours are variables at the top (`--sky`, `--pulse`, `--genuine`, `--danger`) |

**Try it on your laptop:** open `index.html` in any browser (double-click). Nothing to install.

**Change text or colours:** edit the HTML text directly; change a colour once in the `:root { ... }` block of `style.css` and every page follows.

**Deploy on the lab-server VM (Phase 4):**
```bash
sudo mkdir -p /var/www/portal
sudo cp *.html style.css /var/www/portal/
# nginx portal server block:  root /var/www/portal;  index index.html;
```
The padlock comes from nginx + the PulsePoint certificate, not from this HTML.
The small script in `verify.html` is a demo only; real verification checks the PDF signature on the server.
