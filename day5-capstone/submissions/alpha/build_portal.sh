#!/usr/bin/env bash
# Team Alpha - Delta Field Services report portal
# Copies the APPROVED reports from the private bucket (read-only) and
# builds the web page that nginx serves to staff.
#
# Usage on the VM:   sudo bash build_portal.sh alpha-delta-reports-4a62
set -euo pipefail

BUCKET="${1:?usage: build_portal.sh BUCKET_NAME}"
WEB_ROOT="${WEB_ROOT:-/var/www/html}"
GCLOUD="${GCLOUD:-gcloud}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Release marker: the Git commit this page was built from
RELEASE="$(git -C "$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || echo "not-a-git-checkout")"
BUILT_AT="$(date -u '+%Y-%m-%d %H:%M UTC')"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Reading approved reports from gs://$BUCKET/approved/ ..."
"$GCLOUD" storage cp -r "gs://$BUCKET/approved" "$WORK/"

esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

rows=""
count=0
while IFS= read -r -d '' f; do
  rel="${f#"$WORK"/}"                    # approved/siteA/2026-12-03/production.csv
  site="$(echo "$rel" | cut -d/ -f2 | esc)"
  day="$(echo "$rel" | cut -d/ -f3 | esc)"
  name="$(basename "$rel" | esc)"
  # Every data line of the report (header skipped), shown as "field / field / field"
  figures="$(tail -n +2 "$f" | tr -d '\r' | sed 's/,/ \/ /g' | esc | sed 's/$/<br>/' | tr -d '\n')"
  rows+="<tr><td>${site}</td><td>${day}</td><td>${figures}</td><td><a href=\"reports/${rel#approved/}\">${name}</a></td></tr>"
  count=$((count + 1))
done < <(find "$WORK/approved" -type f -print0 | sort -z)

# Publish the files and the page
rm -rf "$WORK/site" && mkdir -p "$WORK/site/reports"
cp -r "$WORK/approved/." "$WORK/site/reports/"

cat > "$WORK/site/index.html" <<HTML
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Delta Field Services - Approved reports</title>
<style>
  body { margin: 0; font-family: Arial, sans-serif; background: #E8E6D9; color: #2F3D56; }
  header { background: #2F3D56; color: #E8E6D9; padding: 24px 32px; }
  header h1 { margin: 0 0 4px; font-size: 26px; }
  header p { margin: 0; opacity: .85; }
  main { padding: 24px 32px; }
  table { border-collapse: collapse; width: 100%; background: #fff; }
  th, td { text-align: left; padding: 10px 12px; border-bottom: 1px solid #D6D1BE; vertical-align: top; }
  th { background: #2F3D56; color: #fff; }
  .meta { margin-top: 16px; font-size: 13px; }
  .release { display: inline-block; background: #2F3D56; color: #fff; padding: 2px 8px; border-radius: 4px; }
</style>
</head>
<body>
<header>
  <h1>Approved production reports</h1>
  <p>Delta Field Services &middot; only versions approved by operations are shown</p>
</header>
<main>
  <table>
    <tr><th>Site</th><th>Date</th><th>Figures (site / date / barrels)</th><th>Download</th></tr>
    ${rows:-<tr><td colspan="4">No approved reports yet.</td></tr>}
  </table>
  <p class="meta">${count} approved report(s) &middot; built ${BUILT_AT} &middot; release <span class="release">${RELEASE}</span></p>
</main>
</body>
</html>
HTML

rm -rf "$WEB_ROOT/reports"
cp -r "$WORK/site/." "$WEB_ROOT/"
echo "Portal updated: ${count} approved report(s), release ${RELEASE}, built ${BUILT_AT}"
