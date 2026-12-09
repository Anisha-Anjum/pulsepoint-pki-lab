# lab-server (VM3, 10.20.0.20)

* `portal/` — ✅ patient portal (HTML/CSS). See `portal/README.md` to open it locally or copy it to nginx.
* `nginx/` — ⬜ to add when the lab is built: `portal.conf` (`portal.pulsepoint.test:443`, TLS 1.3 + 1.2 AEAD, HSTS, HTTP→HTTPS), `upload.conf` (`upload.pulsepoint.test:8443`, `ssl_verify_client on`, `ssl_crl crl-bundle.pem`), `crl.conf` (`http://crl.pulsepoint.test/`). The report's Appendix A.3 shows the upload block.
* `upload-app/` — ⬜ small endpoint that stores a file only after nginx has verified the branch certificate, and logs the branch DN.
