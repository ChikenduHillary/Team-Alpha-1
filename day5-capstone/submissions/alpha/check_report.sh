#!/usr/bin/env bash
# Team Alpha - CI check: is a production report in the agreed format?
# Header must be exactly: site,date,barrels
# Each line: a site, a date (YYYY-MM-DD) and a whole number of barrels.
#
# Usage: bash check_report.sh sample/production.csv
set -euo pipefail

f="${1:-sample/production.csv}"
[ -f "$f" ] || { echo "FAIL: $f not found"; exit 1; }

header="$(head -n 1 "$f" | tr -d '\r')"
if [ "$header" != "site,date,barrels" ]; then
  echo "FAIL: header is '$header', expected 'site,date,barrels'"
  exit 1
fi

awk -F, '
  NR == 1 { next }
  { sub(/\r$/, "") }
  NF != 3 || $1 == "" || $2 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ || $3 !~ /^[0-9]+$/ {
    print "FAIL: line " NR " is not site,YYYY-MM-DD,number: " $0; bad = 1
  }
  END { if (NR < 2) { print "FAIL: no data lines"; bad = 1 } exit bad }
' "$f"

echo "PASS: $f has the right columns and values"
