# Build log (spec §6 "keep a build log")

One line per action. Never paste keys or passphrases here. Reference evidence IDs.

| # | Date | Member | VM | What was done | Why | Evidence |
|---|---|---|---|---|---|---|
| B-01 | 2026-12-__ | M1 | all | Created ubuntu-base, cloned 3 server VMs | Lab topology D2 | E-01 |
| B-02 | | | root-ca | Ran 01-root-init.sh; root fingerprint `____` | Offline root (R4) | E-02 |
| B-03 | | | root-ca + issuing-ca | Ceremony: signed issuing CA; CSR hash read aloud by __, checked by __ | Two-person ceremony | E-03 |
| | | | | | | |
