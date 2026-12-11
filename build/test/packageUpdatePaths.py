#!/usr/bin/env python3
# vim: set expandtab:
#######################################################################################################################
#
#    Create a page of the version changes the package test performed and checked
#
#######################################################################################################################
#
#    Copyright (c) 2026 framp at linux-tips-and-tricks dot de
#
#    This program is free software: you can redistribute it and/or modify
#    it under the terms of the GNU General Public License as published by
#    the Free Software Foundation, either version 3 of the License, or
#    (at your option) any later version.
#
#    This program is distributed in the hope that it will be useful,
#    but WITHOUT ANY WARRANTY; without even the implied warranty of
#    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#    GNU General Public License for more details.
#
#    You should have received a copy of the GNU General Public License
#    along with this program.  If not, see <http://www.gnu.org/licenses/>.
#
#######################################################################################################################
"""Create packageUpdatePaths.html from the log of testPackageUpdates.sh.

Usage: packageUpdatePaths.py <test log> [<output html>]

The log is /var/tmp/raspiBackupPkgTest.<id>.log of a run, or the log of a GitHub run in
packageTest-results/<run id>/. The report next to it (.report) adds result, checks and commit.
Every change of the installed version is drawn with the command which made it. Versions are
sorted with dpkg --compare-versions, so it has to run on a Debian based system.
"""

import functools
import json
import os
import re
import subprocess
import sys


def command(cmd):
    """Short name of a command of the log which can change the installed version, None otherwise."""
    cmd = cmd.strip()
    if "revertMigration.sh" in cmd:
        return "revertMigration.sh"
    m = re.search(r"raspiBackupInstall\.sh(.*)", cmd)
    if m:
        options = m.group(1).split()
        return "installer -p" if "-p" in options or "--prerelease" in options else "installer"
    m = re.match(r"(?:env \S+ )*apt-get (?:-o \S+ )*(install|purge|remove|upgrade)\b(.*)", cmd)
    if m:
        verb, rest = m.group(1), m.group(2)
        if verb != "install":
            return "apt " + verb
        if "--only-upgrade" in rest:
            return "apt upgrade"
        if "raspibackup=" in rest:
            return "apt install =ver"
        if re.search(r"(^|\s)-t\s+\S+", rest):
            return "apt install -t prerelease"
        if "raspibackup/" in rest:
            return "apt install /stable"
        return "apt install"
    return None


# What a user does for a change: the option and the entry of the update menu M3 of raspiBackupConfig.
# Where the test uses apt directly it's the equivalent option. apt upgrade is the update of the system,
# e.g. by unattended-upgrades. apt install of a version and apt purge only prepare a state for the next check.
USER_COMMANDS = {
    "-U": "-U · M3 P1", "-R": "-R · M3 P2", "-p": "-p · M3 P3", "-S": "-S · M3 P4", "-V": "-V · M3 P5",
    "-M": "-M · M3 P6", "-u": "-u · M4",
    "apt install -t prerelease": "-p · M3 P3", "apt install /stable": "-S · M3 P4",
    "apt upgrade": "system update",
    "apt install =ver": "test setup", "apt install": "test setup", "apt purge": "test setup", "apt remove": "test setup",
}


def user_command(cmd):
    m = re.match(r"^rbc (-\w)\b(.*)", cmd)
    if m:
        option, rest = m.group(1), m.group(2).strip()
        if option in USER_COMMANDS:
            return USER_COMMANDS[option]
        return (option + " " + rest).strip() if option == "-F" else option
    return USER_COMMANDS.get(cmd, cmd)


def transitions(log):
    """(section, from, to, command) for every change of the installed version, 'none' if not installed."""
    section, action, installed, rows = "Setup", "", "none", []
    with open(log, errors="replace") as f:
        for line in f:
            m = re.match(r"^=+ \[\d+/\d+\] (.*?) =+", line)
            if m:
                section = m.group(1)
                continue
            m = re.match(r"^--- user: (.*)", line)
            if m:
                action = re.sub(r" \(.*", "", m.group(1).strip()).replace("raspiBackupConfig ", "rbc ")
                action = action.replace("raspiBackupInstall.sh", "installer")
                continue
            m = re.match(r"^\s*\$ (.*)", line)
            if m:
                action = command(m.group(1)) or action
                continue
            if re.match(r"^\s*ok\s+(?:purge|raspibackup removed)", line) and installed != "none":
                rows.append((section, installed, "none", action))
                installed = "none"
                continue
            m = re.match(r"^\s*ok\s+raspibackup (\S+) installed", line)
            if m and m.group(1) != installed:
                rows.append((section, installed, m.group(1), action))
                installed = m.group(1)
    return [(section, old, new, user_command(cmd)) for section, old, new, cmd in rows]


def compare(a, b):
    if a == b:
        return 0
    return -1 if subprocess.run(["dpkg", "--compare-versions", a, "lt", b]).returncode == 0 else 1


def version_kind(version, legacy=False):
    """kind of a version, "none" is the installation without apt before a migration and after its revert"""
    if version == "none":
        return "legacy" if legacy else "none"
    if "+m" in version:
        return "fix"
    m = re.search(r"~(beta|rc)", version)
    if m:
        return m.group(1)
    if re.search(r"-m\d+$", version):
        return "hotfix"
    if re.search(r"-\d+$", version):
        return "minor"
    return "release"


def change_kind(section, old, new, cmd):
    if cmd == "test setup":
        return "setup"
    if old == "none":
        return "migrate" if section.startswith("7.") else "install"
    if new == "none":
        return "revert-migration" if cmd == "revertMigration.sh" or cmd.startswith("-M") else "remove"
    if "+m" in new:
        return "fix"
    if compare(new, old) < 0:
        return "downgrade"
    if re.search(r"~(beta|rc)", new):
        return "prerelease"
    return "update"


def data(rows):
    order, sections = [], {}
    for section, old, new, cmd in rows:
        if section == "Uninstall":    # the purge after section 6 belongs to it
            section = order[-1] if order else section
        if section not in sections:
            sections[section] = []
            order.append(section)
        kind = change_kind(section, old, new, cmd)
        sections[section].append({"from": old, "to": new, "cmd": cmd,
                                  "fromKind": version_kind(old, kind == "migrate"),
                                  "toKind": version_kind(new, kind == "revert-migration"), "kind": kind})
    key = functools.cmp_to_key(compare)
    result = []
    for section in order:
        versions = {v for t in sections[section] for v in (t["from"], t["to"]) if v != "none"}
        result.append({"title": section, "versions": sorted(versions, key=key), "transitions": sections[section]})
    every = {v for s in result for v in s["versions"]}
    return {"sections": result, "versionOrder": sorted(every, key=key)}


def meta(log):
    """Source line of the page from the report of the run."""
    report = re.sub(r"\.log$", "", log) + ".report"
    fields = {}
    if os.path.isfile(report):
        with open(report, errors="replace") as f:
            for line in f:
                m = re.match(r"^\s+(Result|Checks|Source|System|Started):\s+(.*)", line)
                if m and m.group(1) not in fields:
                    fields[m.group(1)] = m.group(2).strip()
    parts = ["Source: " + os.path.basename(log)]
    if "Source" in fields:
        parts.append(fields["Source"])
    if "Result" in fields:
        parts.append(fields["Result"] + (", " + fields["Checks"] if "Checks" in fields else ""))
    if "System" in fields:
        parts.append(fields["System"])
    if "Started" in fields:
        parts.append(fields["Started"].split(",")[0])
    return " · ".join(html_escape(p) for p in parts)


def html_escape(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def main():
    if len(sys.argv) not in (2, 3) or sys.argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0 if len(sys.argv) == 2 else 1
    log = sys.argv[1]
    output = sys.argv[2] if len(sys.argv) == 3 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "packageUpdatePaths.html")
    rows = transitions(log)
    if not rows:
        print(f"No version changes found in {log}")
        return 1
    page = TEMPLATE.replace("@@DATA@@", json.dumps(data(rows), ensure_ascii=False)).replace("@@META@@", meta(log))
    with open(output, "w") as f:
        f.write(page)
    print(f"{len(rows)} version changes written to {output}")
    return 0


TEMPLATE = r'''<title>Package Update Paths</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=IBM+Plex+Mono:wght@400;500&family=IBM+Plex+Sans:wght@400;500;600&display=swap">
<style>
/* Layout: one column; summary matrix of covered paths, then one version-path chart per test section */
:root {
  --bg: #f6f7f9; --surface: #ffffff; --fg: #1d2330; --muted: #5d6676; --line: #dde1e8; --grid: #eceff3;
  --k-update: #1f8a5b; --k-downgrade: #c4621a; --k-prerelease: #3b63c8; --k-fix: #b03a7c;
  --k-install: #6b7383; --k-migrate: #8a6a2a; --k-setup: #a3aab6;
  --font-sans: "IBM Plex Sans", system-ui, -apple-system, "Segoe UI", sans-serif;
  --font-mono: "IBM Plex Mono", ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace;
}
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {
  --bg: #12151b; --surface: #1a1e26; --fg: #e5e8ee; --muted: #9aa3b2; --line: #2c323d; --grid: #222731;
  --k-update: #4cc28c; --k-downgrade: #f08c45; --k-prerelease: #7e9dff; --k-fix: #e472b3;
  --k-install: #9aa3b2; --k-migrate: #d0a85a; --k-setup: #5d6676; color-scheme: dark } }
:root[data-theme="dark"] {
  --bg: #12151b; --surface: #1a1e26; --fg: #e5e8ee; --muted: #9aa3b2; --line: #2c323d; --grid: #222731;
  --k-update: #4cc28c; --k-downgrade: #f08c45; --k-prerelease: #7e9dff; --k-fix: #e472b3;
  --k-install: #9aa3b2; --k-migrate: #d0a85a; --k-setup: #5d6676; color-scheme: dark }
body { background: var(--bg); color: var(--fg); font-family: var(--font-sans); line-height: 1.5; }
.wrap { max-width: 1180px; margin: 0 auto; padding-left: max(16px, env(safe-area-inset-left, 0px)); padding-right: max(16px, env(safe-area-inset-right, 0px)); padding-block: 32px 48px; display: grid; gap: 28px; }
h1 { font-size: 1.75rem; font-weight: 600; margin: 0; text-wrap: balance; letter-spacing: -0.01em; }
h2 { font-size: 1.05rem; font-weight: 600; margin: 0; text-wrap: balance; }
.lede { color: var(--muted); max-width: 68ch; margin: 6px 0 0; }
.meta { font-family: var(--font-mono); font-size: 0.78rem; color: var(--muted); margin-top: 10px; }
.order { font-family: var(--font-mono); font-size: 0.78rem; color: var(--muted); overflow-x: auto; white-space: nowrap; padding: 10px 12px; background: var(--surface); border: 1px solid var(--line); border-radius: 6px; }
.order b { color: var(--fg); font-weight: 500; }
.legend { display: flex; flex-wrap: wrap; gap: 8px 18px; font-size: 0.85rem; }
.legend span { display: inline-flex; align-items: center; gap: 7px; }
.legend i { width: 22px; height: 3px; border-radius: 2px; display: inline-block; }
.panel { background: var(--surface); border: 1px solid var(--line); border-radius: 8px; padding: 18px; display: grid; gap: 12px; min-width: 0; }
.scroll { overflow-x: auto; min-width: 0; }
table.matrix { border-collapse: collapse; font-size: 0.8rem; min-width: 760px; width: 100%; }
.matrix th, .matrix td { border: 1px solid var(--line); padding: 6px 7px; vertical-align: top; text-align: left; }
.matrix thead th { font-weight: 500; color: var(--muted); font-size: 0.72rem; text-transform: uppercase; letter-spacing: 0.05em; }
.matrix tbody th { font-weight: 500; white-space: nowrap; color: var(--muted); font-size: 0.72rem; text-transform: uppercase; letter-spacing: 0.05em; }
.matrix td.empty { background: var(--grid); }
.chip { display: inline-block; font-family: var(--font-mono); font-size: 0.72rem; padding: 1px 6px; margin: 2px 3px 2px 0; border-radius: 4px; border: 1px solid currentColor; white-space: nowrap; }
.note { font-size: 0.85rem; color: var(--muted); max-width: 75ch; margin: 0; }
.sections { display: grid; gap: 18px; }
svg text { font-family: var(--font-mono); }
.sec-head { display: flex; flex-wrap: wrap; align-items: baseline; justify-content: space-between; gap: 6px 16px; }
.sec-head .count { font-family: var(--font-mono); font-size: 0.78rem; color: var(--muted); }
</style>

<div class="wrap">
  <header>
    <h1>Package Update Paths</h1>
    <p class="lede">Every change of the installed raspiBackup version that <code>build/test/testPackageUpdates.sh</code> makes and checks: updates, downgrades, betas, release candidates, fixes of a branch for one tester, and the migration of an installation without apt.</p>
    <div class="meta">@@META@@ · <span id="total"></span> version changes</div>
  </header>

  <section class="panel">
    <h2>Version order (dpkg)</h2>
    <div class="order" id="order"></div>
    <p class="note">A <code>~</code> sorts before everything, so pre-releases come before their release: <code>0.9.11~beta1 &lt; 0.9.11~rc1 &lt; 0.9.11</code>. There are no alphas, a beta is the first pre-release. Hotfixes (<code>-m1</code>), minor fixes (<code>-1</code>) and fixes for one tester (<code>+m972.1</code>) come after it.</p>
  </section>

  <section class="panel">
    <h2>Covered paths</h2>
    <div class="legend" id="legend"></div>
    <div class="scroll"><table class="matrix" id="matrix"></table></div>
    <p class="note">Rows: the installed version, columns: the version afterwards, cells: what a user does for this change. <code>-U · M3 P1</code> is option <code>-U</code> of <code>raspiBackupConfig</code> or entry P1 of its update menu M3 (P2 <code>-R</code>, P3 <code>-p</code>, P4 <code>-S</code>, P5 <code>-V</code>, P6 <code>-M</code>, the revert of a migration). <code>-u · M4</code> is the uninstall. <em>package</em> is the Debian package in any version: a migration from <em>without apt</em> installs the newest version, whatever kind it is, and its revert works from every version. The chart of the section shows the versions. Where the test uses apt directly, the equivalent option is shown. <em>system update</em> is the update of the whole system, e.g. by automatic updates, it updates raspiBackup too. <em>test setup</em> only prepares a state for the next check. Besides these changes the test checks refusals, e.g. <code>-R</code> below the oldest release, <code>-p</code> without a newer pre-release, <code>-S</code> on a release, <code>-V</code> with a version which isn't available or has a severe bug, and that nobody but the tester is offered a fix.</p>
  </section>

  <section class="sections" id="sections"></section>
</div>

<script>
const DATA = @@DATA@@;
const KINDS = {
  update: ["Update", "var(--k-update)"],
  downgrade: ["Downgrade, revert", "var(--k-downgrade)"],
  prerelease: ["Into beta, rc", "var(--k-prerelease)"],
  fix: ["Fix for one tester", "var(--k-fix)"],
  install: ["Install, purge", "var(--k-install)"],
  remove: ["Install, purge", "var(--k-install)"],
  migrate: ["Migration, revert", "var(--k-migrate)"],
  "revert-migration": ["Migration, revert", "var(--k-migrate)"],
  setup: ["Test setup, not a user path", "var(--k-setup)"],
};
const VKIND = { none: "not installed", legacy: "without apt", package: "package", release: "release", hotfix: "hotfix", minor: "minor fix", fix: "tester fix", beta: "beta", rc: "rc" };
const ROWS = ["none", "legacy", "package", "release", "hotfix", "minor", "fix", "beta", "rc"];
const NS = "http://www.w3.org/2000/svg";
const esc = s => s.replace(/[&<>]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" }[c]));
const all = DATA.sections.flatMap(s => s.transitions);
document.getElementById("total").textContent = all.length;
document.getElementById("order").innerHTML = DATA.versionOrder.map(v => /[~+]|-/.test(v) ? v : "<b>" + v + "</b>").join(" &lt; ");

// legend
const seen = new Set();
document.getElementById("legend").innerHTML = Object.entries(KINDS).filter(([, [l]]) => !seen.has(l) && seen.add(l))
  .map(([, [l, c]]) => `<span><i style="background:${c}"></i>${l}</span>`).join("");

// matrix: installed kind -> kind afterwards. A migration installs the newest version, whatever kind it is,
// and its revert works from any version: both are shown as "package", the charts show the versions
const toKind = (tr) => tr.kind === "migrate" ? "package" : tr.to === "none" ? (tr.kind === "revert-migration" ? "legacy" : "none") : tr.toKind;
const fromKind = (tr) => tr.kind === "revert-migration" ? "package" : tr.from === "none" ? (tr.kind === "migrate" ? "legacy" : "none") : tr.fromKind;
const used = new Set(all.flatMap(t => [fromKind(t), toKind(t)]));
const order = ROWS.filter(k => used.has(k));
const cells = {};
for (const tr of all) {
  const key = fromKind(tr) + ">" + toKind(tr);
  (cells[key] ||= new Map()).set(tr.cmd + "|" + tr.kind, (cells[key].get(tr.cmd + "|" + tr.kind) || 0) + 1);
}
let html = "<thead><tr><th>installed ↓ / afterwards →</th>" + order.map(k => `<th>${VKIND[k]}</th>`).join("") + "</tr></thead><tbody>";
for (const r of order) {
  html += `<tr><th>${VKIND[r]}</th>`;
  for (const c of order) {
    const m = cells[r + ">" + c];
    if (!m) { html += `<td class="empty"></td>`; continue; }
    html += "<td>" + [...m].map(([k, n]) => { const [cmd, kind] = k.split("|"); return `<span class="chip" style="color:${KINDS[kind][1]}" title="${n}×">${esc(cmd)}${n > 1 ? " ×" + n : ""}</span>`; }).join("") + "</td>";
  }
  html += "</tr>";
}
document.getElementById("matrix").innerHTML = html + "</tbody>";

// one version-path chart per section
const el = (name, attrs, parent) => { const e = document.createElementNS(NS, name); for (const k in attrs) e.setAttribute(k, attrs[k]); parent && parent.appendChild(e); return e; };
const host = document.getElementById("sections");
for (const sec of DATA.sections) {
  const trs = sec.transitions, n = trs.length;
  const legacy = sec.title.startsWith("7.");
  const rows = [...sec.versions].reverse().concat([legacy ? "without apt / none" : "not installed"]);
  const rowOf = v => v === "none" ? rows.length - 1 : rows.indexOf(v);
  const padL = 150, colW = 96, rowH = 24, top = 14, chipH = 44;
  const W = padL + n * colW + 24, gridH = rows.length * rowH, H = top + gridH + 14 + chipH;
  const panel = document.createElement("article"); panel.className = "panel";
  panel.innerHTML = `<div class="sec-head"><h2>${esc(sec.title)}</h2><span class="count">${n} changes</span></div>`;
  const scroll = document.createElement("div"); scroll.className = "scroll"; panel.appendChild(scroll);
  const svg = el("svg", { viewBox: `0 0 ${W} ${H}`, width: W, height: H, role: "img", "aria-label": sec.title }, scroll);
  const defs = el("defs", {}, svg);
  for (const k of Object.keys(KINDS)) {
    const m = el("marker", { id: `a-${k}-${host.children.length}`, viewBox: "0 0 10 10", refX: "8", refY: "5", markerWidth: "7", markerHeight: "7", orient: "auto-start-reverse" }, defs);
    el("path", { d: "M0,1 L9,5 L0,9 z", style: `fill:${KINDS[k][1]}` }, m);
  }
  const y = i => top + i * rowH + rowH / 2;
  rows.forEach((v, i) => {
    el("line", { x1: padL - 8, x2: W - 10, y1: y(i), y2: y(i), style: "stroke:var(--grid)", "stroke-width": 1 }, svg);
    const t = el("text", { x: padL - 14, y: y(i) + 4, "text-anchor": "end", "font-size": 11.5, style: `fill:${i === rows.length - 1 ? "var(--muted)" : "var(--fg)"}` }, svg);
    t.textContent = v;
  });
  const xs = k => padL + 10 + k * colW;
  trs.forEach((tr, k) => {
    const x1 = xs(k), x2 = xs(k + 1), y1 = y(rowOf(tr.from)), y2 = y(rowOf(tr.to)), c = KINDS[tr.kind][1];
    el("path", { d: `M${x1},${y1} C${x1 + colW * 0.5},${y1} ${x2 - colW * 0.5},${y2} ${x2 - 7},${y2}`, fill: "none", style: `stroke:${c}`, "stroke-width": 2.4, "stroke-dasharray": tr.kind === "setup" ? "5 4" : "none", "marker-end": `url(#a-${tr.kind}-${host.children.length})` }, svg);
    // command under the step
    const cy = top + gridH + 12, mx = (x1 + x2) / 2;
    el("rect", { x: mx - colW / 2 + 5, y: cy, width: colW - 10, height: chipH - 6, rx: 4, fill: "none", style: `stroke:${c}`, "stroke-width": 1 }, svg);
    const words = tr.cmd.split(" "), lines = words.length > 2 ? [words.slice(0, 2).join(" "), words.slice(2).join(" ")] : [tr.cmd];
    lines.forEach((ln, j) => {
      const t = el("text", { x: mx, y: cy + (lines.length === 1 ? 23 : 16 + j * 14), "text-anchor": "middle", "font-size": 10.5, style: `fill:${c}` }, svg);
      t.textContent = ln;
    });
    const tt = el("title", {}, svg.lastChild); tt.textContent = `${tr.from} → ${tr.to} (${tr.cmd})`;
  });
  // nodes on top of the lines
  const states = [trs[0].from, ...trs.map(t => t.to)];
  states.forEach((v, k) => el("circle", { cx: xs(k), cy: y(rowOf(v)), r: 3.6, style: "fill:var(--surface);stroke:var(--fg)", "stroke-width": 1.4 }, svg));
  host.appendChild(panel);
}
</script>
'''

if __name__ == "__main__":
    sys.exit(main())
