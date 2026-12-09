# Evidence register

Name every screenshot / log extract `E-xx_short-name.png` and list it here.
**Never** include private keys, passphrases or real personal data.

| ID | File | What it shows | Test / requirement | Date | Member |
|---|---|---|---|---|---|
| E-01 | E-01_isolation.png | ping to internet fails, portal works; root-ca powered off | spec §6, demo step 1 | | |
| E-02 | E-02_root-cert.png | `openssl x509 -text` of root: CA:TRUE, keyCertSign, 10 y | R4 | | |
| E-03 | E-03_selftest.png | `tests/pki-selftest.sh` → PASS 28 / FAIL 0 | R4–R7, R13 | | |
