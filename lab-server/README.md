# lab-server (container `lab-server`, 10.20.0.20)

The applications that run behind nginx on the lab server. nginx itself is configured in
[`docker/lab-server/nginx/`](../docker/lab-server/nginx/) and started by `docker/bin/pp-lab-server-start`.

| Folder | What it is | Address |
|---|---|---|
| `webapp/` | PulsePoint Trust website (Flask): sign-in with roles (patient, doctor, technician, pathologist, branch, IT admin), reports, *Check a report*, Trust center, security operations dashboard | `https://portal.pulsepoint.test` (nginx 443 > 127.0.0.1:5002) |
| `upload-app/` | Branch upload endpoint. nginx accepts a request only after the branch PC's client certificate passes the chain, EKU, date and CRL checks; the app stores the file and logs the branch name | `https://upload.pulsepoint.test:8443/upload` (nginx 8443 > 127.0.0.1:5001) |

Security of the website: password hashes (scrypt/PBKDF2), lock-out after 5 wrong passwords for 5 minutes,
`Secure`/`HttpOnly`/`SameSite=Strict` cookies, CSRF tokens, Content Security Policy and an audit log.
All accounts and patients are synthetic.

Start or restart both apps: `powershell -ExecutionPolicy Bypass -File .\setup-lab.ps1 -Do web` (from the `docker` folder).
