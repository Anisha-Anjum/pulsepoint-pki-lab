# Diagrams — final set (numbers match the report)

| Figure | What it shows | Report section | Picture | Editable |
|---|---|---|---|---|
| **Figure 1** | Data-flow diagram: trust boundaries TB-1…TB-6, flows F1…F13, asset IDs | 2 | `png/fig1-dfd.png` | `drawio/fig1-dfd.drawio` |
| **Figure 2** | PKI hierarchy and certificate profiles | 3.1 | `png/fig2-ca-hierarchy.png` | `drawio/fig2-ca-hierarchy.drawio` |
| **Figure 3** | Docker lab: containers on an internal network | 4 | `png/fig3-lab-topology.png` | `drawio/fig3-lab-topology.drawio` |
| **Figure C1** | Attack tree: get a certificate trusted for the portal | App. C | `png/figC1-attack-tree-portal-cert.png` | `drawio/figC1-….drawio` |
| **Figure C2** | Attack tree: make a forged report look genuine | App. C | `png/figC2-attack-tree-forged-report.png` | `drawio/figC2-….drawio` |
| **Figure C3** | Attack tree: AI-driven impersonation | App. C | `png/figC3-attack-tree-ai-impersonation.png` | `drawio/figC3-….drawio` |
| **Figure C4** | Branch upload with mutual TLS (sequence) | App. C | `png/figC4-mtls-upload.png` | paste `src/figC4-mtls-upload.mmd` into draw.io: *Arrange → Insert → Advanced → Mermaid* |

* `png/` – for Word / slides (high resolution). `svg/` – sharp at any size.
* `drawio/` – open at <https://app.diagrams.net> (*File → Open from → Device*) or the draw.io desktop app, then move boxes, change text or colours. Connectors are straight lines; drag them to tidy up.
* `src/` – the source each picture was made from (Graphviz `.dot`, Mermaid `.mmd`). If you change a source: `dot -Tpng -Gdpi=200 src/fig1-dfd.dot -o png/fig1-dfd.png` and `python3 tools/dot2drawio.py src/fig1-dfd.dot drawio/fig1-dfd.drawio`.
* If you edit a diagram in draw.io, export it again as PNG (*File → Export as → PNG, 200% zoom*) and replace the picture in the report, keeping the same figure number and caption.

---

## How to explain each diagram in the viva

**Figure 1: data-flow diagram.** Boxes are parts of the system, arrows (F1 to F13) show where data goes, and the dashed frames are **trust boundaries** (TB). Wherever an arrow crosses a frame there is a chance to attack, so that is where protection is needed. For example, F1 (patient to portal) crosses the internet, so it uses HTTPS. F3 (branch to upload) crosses the branch's internet link, so it uses mutual TLS. **TB-6 is the human boundary:** the people who approve certificates can themselves be fooled by an AI voice clone. Each box carries an A-xx label, the number in the asset list (Table C1).

**Figure 2: PKI hierarchy.** At the top is the **Root CA**, which stays switched off and runs only during the ceremony. The root signs only the **Issuing CA**. The Issuing CA gives three kinds of certificate: server, branch device and pathologist signer. Each one is limited to its job by its **EKU**, so one cannot do another's work. **pathlen 0** stops the Issuing CA from creating new CAs, and **name constraints** stop it from issuing for any name outside `pulsepoint.test`. The two CRLs list revoked certificates. *Likely question:* why two tiers? Answer: if the Issuing CA key is stolen, the root can revoke it and sign a new one, and nobody has to install a new root.

**Figure 3: the Docker lab.** Docker containers on one PC, on an `internal` network with no internet. The root-ca container has no network at all and exists only during the ceremony. CSRs, certificates and CRLs move through the "usb" volume; private keys never do. All tests run from branch-client against lab-server. The root certificate is installed only in the lab Firefox container.

**Figures C1 to C3: attack trees.** The red box on the left is the attacker's goal. To its right are the ways to reach it (OR: any one is enough), then more specific steps. Green boxes are our controls and the test (TC-xx) that proves each one. Explain one path at a time, for example: "the attacker phones with a cloned MD voice; our rule needs two approvers and a call-back to a known number; TC-13 shows the request was refused."

**Figure C4: mutual TLS sequence.** Time runs from top to bottom. Both the server and the branch PC present a certificate. The server checks four things: chain, EKU = clientAuth, validity dates and the CRL. If any check fails, the request never reaches the app, the reason is written to the log and nothing is stored.
