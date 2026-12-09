# Authorization statement for our own testing (attach to the Week-4 proposal) · R14

**Course:** CSE487 Cyber Security, Ethics and Law — Fall 2026, East West University
**Project:** PulsePoint Trust — PKI and Secure Communication for PulsePoint Diagnostics (Track 2)
**Group:** ______  **Members (name, ID):** __________________________________________

1. **Systems in scope.** All testing is limited to four virtual machines that we own and operate on the laptop of ______ (`root-ca` 10.20.0.10, `issuing-ca` 10.20.0.11, `lab-server` 10.20.0.20, `branch-client` 10.20.0.30) on a VirtualBox *internal* network named `pulsepoint-lab` with no route to the internet or the university network.
2. **Names.** We issue certificates only for names under the reserved `.test` domain (`*.pulsepoint.test`). We will not request certificates from any public or licensed certifying authority.
3. **Out of scope.** University, third-party, public and real-organisation systems; any network other than `pulsepoint-lab`. Testing tools (testssl.sh, Wireshark, openssl s_client, curl) run only inside the lab.
4. **Data.** Only synthetic patient data is used. No real names, NID numbers, phone numbers or results.
5. **AI-driven threat.** The impersonation test is a *written role-play*. We will not create synthetic voice or video of any real person.
6. **Keys.** Private keys and passphrases are never placed in git, shared drives, chats or AI tools. Lab root certificate is installed only in the `branch-client` VM. At the end of the semester we destroy all lab CA keys and remove the root certificate, and record this in the report.
7. **Findings.** Any real vulnerability we discover by accident is reported only to the course instructor.
8. **Period.** From the date of approval until the end of Fall 2026.

We confirm that every member has read the project rules (spec §14) and agrees to them.

Signatures / date: ______________________   Instructor approval: ______________________
