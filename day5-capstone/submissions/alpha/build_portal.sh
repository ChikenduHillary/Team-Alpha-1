#!/usr/bin/env bash
# Team Alpha - Delta Field Services head-office portal
# Reads the private bucket (read-only) and builds the page nginx serves:
# one row per field site showing whether today's report is missing,
# waiting for approval, or approved, and how many versions arrived.
#
# Usage on the VM:   sudo bash build_portal.sh alpha-delta-reports-4a62 [YYYY-MM-DD]
set -euo pipefail

BUCKET="${1:?usage: build_portal.sh BUCKET_NAME [REPORT_DATE]}"
REPORT_DATE="${2:-2026-12-03}"
SITES="${SITES:-siteA siteB siteC}"
WEB_ROOT="${WEB_ROOT:-/var/www/html}"
GCLOUD="${GCLOUD:-gcloud}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

RELEASE="$(git -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || echo "not-a-git-checkout")"
BUILT_AT="$(date -u '+%Y-%m-%d %H:%M UTC')"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/approved"

echo "Reading gs://$BUCKET (read-only) for $REPORT_DATE ..."
# Every version of every uploaded report
"$GCLOUD" storage ls -a "gs://$BUCKET/reports/**" > "$WORK/versions.txt" 2>/dev/null || true
# Reports that exist right now (a deleted report leaves only hidden old versions)
"$GCLOUD" storage ls "gs://$BUCKET/reports/**" > "$WORK/live.txt" 2>/dev/null || true
# The approved copies
"$GCLOUD" storage cp -r "gs://$BUCKET/approved" "$WORK/" >/dev/null 2>&1 || true

esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

cards=""; n_ok=0; n_wait=0; n_missing=0; n_sites=0
for site in $SITES; do
  n_sites=$((n_sites + 1))
  key="reports/$site/$REPORT_DATE/production.csv"
  if grep -q "/$key\$" "$WORK/live.txt"; then
    versions="$(grep -c "/$key#" "$WORK/versions.txt" || true)"
  else
    versions=0
  fi
  approved_file="$WORK/approved/$site/$REPORT_DATE/production.csv"
  site_h="$(printf '%s' "$site" | esc)"
  letter="$(printf '%s' "${site: -1}" | tr '[:lower:]' '[:upper:]' | esc)"

  if [ -f "$approved_file" ]; then
    figure="$(tail -n +2 "$approved_file" | tr -d '\r' | head -n 1 | cut -d, -f3 | sed ':a;s/\B[0-9]\{3\}\>/,&/;ta' | esc)"
    state="ok"; badge="Approved"
    big="${figure}<small> bbl</small>"
    foot="<a class=\"btn\" href=\"reports/$site_h/$REPORT_DATE/production.csv\" download>Download CSV</a>"
    n_ok=$((n_ok + 1))
  elif [ "$versions" -gt 0 ]; then
    state="wait"; badge="Awaiting approval"
    big="<span class=\"muted\">Hidden</span>"
    foot="<span class=\"hint\">Figure appears once operations approves a version</span>"
    n_wait=$((n_wait + 1))
  else
    state="miss"; badge="Not received"
    big="<span class=\"muted\">&mdash;</span>"
    foot="<span class=\"hint\">Site may be offline. Its outbox will retry automatically</span>"
    n_missing=$((n_missing + 1))
  fi
  dots=""
  for _ in $(seq 1 "$versions"); do dots+="<i></i>"; done
  if [ "$versions" -gt 1 ]; then
    vtext="${versions} versions kept (duplicate or correction)"
  elif [ "$versions" -eq 1 ]; then
    vtext="1 version received"
  else
    vtext="No uploads yet"
  fi
  cards+="<article class=\"site $state\"><div class=\"top\"><div class=\"avatar\">${letter}</div><div><h3>Site ${letter}</h3><p>Field office</p></div><span class=\"badge\"><span class=\"dot\"></span>${badge}</span></div><div class=\"figure\">${big}</div><div class=\"versions\">${dots:+<span class=\"vdots\">${dots}</span>}${vtext}</div><div class=\"foot\">${foot}</div></article>"
done
pct=$(( n_sites > 0 ? n_ok * 100 / n_sites : 0 ))

rm -rf "$WORK/site" && mkdir -p "$WORK/site/reports"
cp -r "$WORK/approved/." "$WORK/site/reports/"

cat > "$WORK/site/index.html" <<HTML
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="60">
<title>Delta Field Services &middot; Report portal</title>
<style>
  :root { --navy:#2F3D56; --navy2:#1F2A3E; --sand:#E8E6D9; --card:#FFFFFF; --line:#E6E2D3;
          --ok:#1F8A4C; --okbg:#E3F4E8; --wait:#2563A8; --waitbg:#E3EDF9; --miss:#B4412E; --missbg:#FBE7E2; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: "Segoe UI", system-ui, -apple-system, Roboto, Arial, sans-serif; background: var(--sand); color: var(--navy); }
  .bar { background: linear-gradient(120deg, var(--navy2), var(--navy)); color:#fff; padding: 18px 40px; display:flex; align-items:center; gap:16px; }
  .logo { width:40px; height:40px; border-radius:10px; background: var(--sand); color: var(--navy); display:grid; place-items:center; font-weight:800; letter-spacing:-1px; }
  .bar h1 { margin:0; font-size:18px; font-weight:600; }
  .bar p { margin:2px 0 0; font-size:13px; opacity:.7; }
  .live { margin-left:auto; display:flex; align-items:center; gap:8px; font-size:13px; background: rgba(255,255,255,.08); padding:8px 14px; border-radius:999px; }
  .live .pulse { width:8px; height:8px; border-radius:50%; background:#4ADE80; box-shadow:0 0 0 0 rgba(74,222,128,.7); animation:pulse 2s infinite; }
  @keyframes pulse { 70% { box-shadow:0 0 0 10px rgba(74,222,128,0); } 100% { box-shadow:0 0 0 0 rgba(74,222,128,0); } }
  main { max-width:1180px; margin:0 auto; padding:36px 40px 48px; }
  .hero { display:flex; justify-content:space-between; align-items:flex-end; gap:24px; flex-wrap:wrap; margin-bottom:28px; }
  .hero h2 { margin:0; font-size:34px; letter-spacing:-.5px; }
  .hero .sub { margin:6px 0 0; opacity:.7; }
  .progress { min-width:280px; }
  .progress .lbl { display:flex; justify-content:space-between; font-size:13px; margin-bottom:8px; }
  .track { height:10px; background:#D8D3C1; border-radius:999px; overflow:hidden; }
  .fill { height:100%; width:${pct}%; background: linear-gradient(90deg, #3FB370, var(--ok)); border-radius:999px; }
  .stats { display:grid; grid-template-columns: repeat(3, 1fr); gap:16px; margin-bottom:28px; }
  .stat { background: var(--card); border-radius:16px; padding:20px 22px; box-shadow: 0 1px 2px rgba(31,42,62,.06), 0 8px 24px rgba(31,42,62,.06); }
  .stat b { display:block; font-size:36px; line-height:1.1; }
  .stat span { font-size:14px; opacity:.7; }
  .stat.ok b { color: var(--ok); } .stat.wait b { color: var(--wait); } .stat.miss b { color: var(--miss); }
  .grid { display:grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap:20px; }
  .site { background: var(--card); border-radius:18px; padding:22px; display:flex; flex-direction:column; gap:18px;
          box-shadow: 0 1px 2px rgba(31,42,62,.06), 0 10px 30px rgba(31,42,62,.08); transition: transform .15s ease; }
  .site:hover { transform: translateY(-3px); }
  .top { display:flex; align-items:center; gap:12px; }
  .avatar { width:44px; height:44px; border-radius:12px; display:grid; place-items:center; font-weight:800; font-size:18px; }
  .top h3 { margin:0; font-size:17px; } .top p { margin:2px 0 0; font-size:13px; opacity:.6; }
  .badge { margin-left:auto; display:inline-flex; align-items:center; gap:6px; font-size:12px; font-weight:600; padding:6px 10px; border-radius:999px; white-space:nowrap; }
  .badge .dot { width:7px; height:7px; border-radius:50%; background: currentColor; }
  .ok .avatar, .ok .badge { background: var(--okbg); color: var(--ok); }
  .wait .avatar, .wait .badge { background: var(--waitbg); color: var(--wait); }
  .miss .avatar, .miss .badge { background: var(--missbg); color: var(--miss); }
  .figure { font-size:40px; font-weight:700; letter-spacing:-1px; }
  .figure small { font-size:16px; font-weight:500; opacity:.6; letter-spacing:0; }
  .muted { opacity:.35; }
  .versions { display:flex; align-items:center; gap:10px; font-size:13px; opacity:.8; }
  .vdots { display:inline-flex; gap:4px; } .vdots i { width:10px; height:10px; border-radius:3px; background: var(--navy); opacity:.75; }
  .foot { border-top:1px solid var(--line); padding-top:16px; min-height:54px; display:flex; align-items:center; }
  .btn { display:inline-block; background: var(--navy); color:#fff; text-decoration:none; padding:10px 16px; border-radius:10px; font-size:14px; font-weight:600; }
  .btn:hover { background: var(--navy2); }
  .hint { font-size:13px; opacity:.65; }
  footer { margin-top:32px; display:flex; gap:12px; flex-wrap:wrap; font-size:13px; opacity:.75; align-items:center; }
  .chip { background: var(--navy); color:#fff; padding:4px 10px; border-radius:999px; font-family: Consolas, monospace; }
  @media (max-width:720px) { .stats { grid-template-columns:1fr; } main, .bar { padding-left:20px; padding-right:20px; } }
</style>
</head>
<body>
<div class="bar">
  <div class="logo">DF</div>
  <div><h1>Delta Field Services</h1><p>Head office report portal</p></div>
  <div class="live"><span class="pulse"></span>Live &middot; updated ${BUILT_AT}</div>
</div>
<main>
  <section class="hero">
    <div><h2>Daily production reports</h2><p class="sub">Reporting day ${REPORT_DATE} &middot; staff see approved figures only</p></div>
    <div class="progress"><div class="lbl"><span>Sites approved</span><b>${n_ok} of ${n_sites}</b></div><div class="track"><div class="fill"></div></div></div>
  </section>
  <section class="stats">
    <div class="stat ok"><b>${n_ok}</b><span>Approved</span></div>
    <div class="stat wait"><b>${n_wait}</b><span>Awaiting approval</span></div>
    <div class="stat miss"><b>${n_missing}</b><span>Not received</span></div>
  </section>
  <section class="grid">
    ${cards}
  </section>
  <footer>
    <span>Release <span class="chip">${RELEASE}</span></span>
    <span>&middot; Source: private Cloud Storage bucket, read-only</span>
    <span>&middot; Every version is kept; nothing is overwritten</span>
  </footer>
</main>
</body>
</html>
HTML

rm -rf "$WEB_ROOT/reports"
cp -r "$WORK/site/." "$WEB_ROOT/"
echo "Portal updated for $REPORT_DATE: $n_ok approved, $n_wait awaiting approval, $n_missing not received (release $RELEASE)"
