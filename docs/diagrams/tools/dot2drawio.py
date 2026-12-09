#!/usr/bin/env python3
"""Convert a Graphviz .dot file into an editable draw.io (diagrams.net) file.

Uses Graphviz's own layout (dot -Tjson) for positions, then writes draw.io
shapes: one box per node, one dashed frame per cluster (trust boundary), and
one connector per edge. Open the result in https://app.diagrams.net or the
draw.io desktop app and move/edit anything.

Usage:  python3 dot2drawio.py input.dot output.drawio
"""
import json, subprocess, sys
from xml.sax.saxutils import escape

SHAPE = {"cylinder": "shape=cylinder3;boundedLbl=1;size=8;"}


def lab(s):
    s = (s or "").replace("\\n", "\n").replace("\\l", "\n")
    return escape(s).replace("\n", "&lt;br&gt;").replace('"', "&quot;")


def main(src, out):
    g = json.loads(subprocess.run(["dot", "-Tjson", src], check=True, capture_output=True, text=True).stdout)
    H = float(g["bb"].split(",")[3])
    cells, nid = [], {}

    def add(xml):
        cells.append(xml)

    # clusters first so they sit behind the nodes
    for o in g.get("objects", []):
        if "nodes" in o and o.get("name", "").startswith("cluster"):
            x1, y1, x2, y2 = map(float, o["bb"].split(","))
            stroke = o.get("color", "#64748b")
            dashed = "1" if "dashed" in o.get("style", "") else "0"
            add(f'<mxCell id="c{o["_gvid"]}" value="{lab(o.get("label",""))}" style="rounded=0;whiteSpace=wrap;html=1;'
                f'fillColor=none;strokeColor={stroke};dashed={dashed};verticalAlign=top;align=left;spacingLeft=6;'
                f'fontColor={o.get("fontcolor", stroke)};fontSize=12;" vertex="1" parent="1">'
                f'<mxGeometry x="{x1:.0f}" y="{H - y2:.0f}" width="{x2 - x1:.0f}" height="{y2 - y1:.0f}" as="geometry"/></mxCell>')

    for o in g.get("objects", []):
        if "nodes" in o or "pos" not in o:
            continue
        x, y = map(float, o["pos"].split(","))
        w, h = float(o["width"]) * 72, float(o["height"]) * 72
        style = o.get("style", "")
        st = ("rounded=1;" if "rounded" in style else "") + SHAPE.get(o.get("shape", ""), "")
        st += f'whiteSpace=wrap;html=1;fillColor={o.get("fillcolor", "#ffffff")};strokeColor={o.get("color", "#333333")};'
        st += f'fontColor={o.get("fontcolor", "#111111")};fontSize=11;arcSize=18;'
        if "dashed" in style:
            st += "dashed=1;"
        nid[o["_gvid"]] = f'n{o["_gvid"]}'
        add(f'<mxCell id="n{o["_gvid"]}" value="{lab(o.get("label", o["name"]))}" style="{st}" vertex="1" parent="1">'
            f'<mxGeometry x="{x - w / 2:.0f}" y="{H - y - h / 2:.0f}" width="{w:.0f}" height="{h:.0f}" as="geometry"/></mxCell>')

    for e in g.get("edges", []):
        st = f'endArrow=block;endFill=1;html=1;rounded=1;strokeColor={e.get("color", "#475569")};fontSize=10;'
        if "dashed" in e.get("style", ""):
            st += "dashed=1;"
        if e.get("arrowhead") == "tee":
            st = st.replace("endArrow=block;endFill=1;", "endArrow=baseDash;endFill=0;")
        add(f'<mxCell id="e{e["_gvid"]}" value="{lab(e.get("label", ""))}" style="{st}" edge="1" parent="1" '
            f'source="{nid[e["tail"]]}" target="{nid[e["head"]]}"><mxGeometry relative="1" as="geometry"/></mxCell>')

    xml = ('<mxfile host="pulsepoint-dot2drawio"><diagram name="Page-1"><mxGraphModel dx="1200" dy="800" grid="1" gridSize="10" '
           'guides="1" tooltips="1" connect="1" arrows="1" fold="1" page="0" math="0" shadow="0"><root>'
           '<mxCell id="0"/><mxCell id="1" parent="0"/>' + "".join(cells) + '</root></mxGraphModel></diagram></mxfile>')
    open(out, "w").write(xml)
    print(f"{out}: {len([c for c in cells if 'vertex' in c])} shapes, {len(g.get('edges', []))} connectors")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
