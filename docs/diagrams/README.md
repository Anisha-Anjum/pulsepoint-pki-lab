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

## Viva-র জন্য: কোন diagram কীভাবে ব্যাখ্যা করবে

**Figure 1 – Data-flow diagram.** বাক্সগুলো হলো সিস্টেমের অংশ, তীরগুলো (F1…F13) হলো ডেটা কোথা থেকে কোথায় যাচ্ছে, আর dashed ফ্রেমগুলো **trust boundary** (TB)। যেখানে একটা তীর একটা ফ্রেম পার হয়, সেখানেই আক্রমণের সুযোগ থাকে, তাই সেখানেই নিরাপত্তা লাগে। যেমন F1 (রোগী → portal) Internet পার হয়, তাই HTTPS। F3 (ব্রাঞ্চ → upload) ব্রাঞ্চের ইন্টারনেট পার হয়, তাই mutual TLS। **TB-6 মানুষের boundary:** যাঁরা certificate অনুমোদন দেন, AI voice-clone দিয়ে তাঁদেরকেই ঠকানো যায়। প্রতিটা বাক্সে A-xx লেখা আছে, যেটা asset list-এর (Table C1) নম্বর।

**Figure 2 – PKI hierarchy.** উপরে **Root CA**, যেটা বন্ধ থাকে আর শুধু ceremony-তে চালু হয়। Root শুধু **Issuing CA**-কে sign করে। Issuing CA তিন রকম certificate দেয়: server, branch device আর pathologist signer। প্রতিটার কাজ **EKU** দিয়ে সীমিত, তাই একটা দিয়ে অন্যটার কাজ করা যায় না। **pathlen 0** থাকায় Issuing CA নতুন CA বানাতে পারে না, আর **name constraints** থাকায় `pulsepoint.test` ছাড়া অন্য কোনো নামে certificate দিতে পারে না। দুটো CRL হলো বাতিল certificate-এর তালিকা। *প্রশ্ন আসতে পারে:* দুই স্তর কেন? উত্তর: Issuing CA-র key চুরি হলে Root দিয়ে সেটা বাতিল করে নতুন একটা বানানো যায়, কাউকে নতুন root install করতে হয় না।

**Figure 3 – Lab (Docker).** একটা PC-তে Docker container, একটা `internal` network-এ, যেখানে ইন্টারনেট নেই। root-ca container-এর কোনো network নেই, আর এটা শুধু ceremony-র সময় থাকে। CSR, certificate আর CRL "usb" volume দিয়ে যায়, private key কখনো যায় না। সব test branch-client থেকে lab-server-এ চালানো হয়। Root cert শুধু ল্যাবের Firefox container-এ থাকে।

**Figure C1–C3 – Attack tree.** বাঁয়ে লাল বাক্সে attacker-এর লক্ষ্য। তার ডানে লক্ষ্যে পৌঁছানোর উপায়গুলো (OR, যেকোনো একটাই যথেষ্ট), তারপর আরো নির্দিষ্ট পদক্ষেপ। সবুজ বাক্স হলো আমাদের control, আর কোন test (TC-xx) সেটা প্রমাণ করে। ব্যাখ্যা করার সময় একটা পথ ধরে বলো: "attacker MD-র গলা নকল করে ফোন করল → আমাদের নিয়মে দুজন approver আর পরিচিত নম্বরে call-back লাগে → TC-13-এ দেখিয়েছি request আটকে গেছে।"

**Figure C4 – mutual TLS sequence.** উপর থেকে নিচে সময় এগোয়। Server আর branch দুজনেই certificate দেখায়। Server চারটা জিনিস চেক করে: chain, EKU = clientAuth, মেয়াদ আর CRL। কোনোটা fail করলে request app পর্যন্ত পৌঁছায়ই না, log-এ কারণ লেখা থাকে, আর কিছু store হয় না।
