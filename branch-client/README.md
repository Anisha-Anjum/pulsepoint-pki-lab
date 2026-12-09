# branch-client (Phase 5) — coming next

Will contain:
* `upload.sh` — branch upload with the device certificate (curl, TLS 1.3, CA pinned to PulsePoint root)
* `legacy-pc-test.sh` — emulates the old branch PC (TLS 1.0 / weak suites) to show the server refuses it (TC-09, TC-10)
* `queue/` — offline upload queue for link failures (TC-22)
