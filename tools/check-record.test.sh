#!/bin/sh
# Shows that tools/check-record.sh passes appended lines and refuses every removed, changed or moved line.
# Usage: sh tools/check-record.test.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
H=$(printf 'a%.0s' 1 2 3 4 | sed 's/a/0123456789abcdef/g')
roots="root 1 sha256 $H
installer sha256 $(printf '%s' "$H" | tr 0 1)"
w() { printf 'wardensec-withdrawals 1\n'; for s in "$@"; do printf 'withdraw %s\n' "$s"; done; printf 'end\n'; }
fails=0
case_() { # name expect(ok|refuse) base-roots base-withdrawals head-roots head-withdrawals: each without its last newline, "-" for no file
  rm -rf "$t/b" "$t/h" && mkdir "$t/b" "$t/h"
  [ "$3" = - ] || printf '%s\n' "$3" >"$t/b/ROOTS.txt"
  [ "$4" = - ] || printf '%s\n' "$4" >"$t/b/WITHDRAWALS.txt"
  [ "$5" = - ] || printf '%s\n' "$5" >"$t/h/ROOTS.txt"
  [ "$6" = - ] || printf '%s\n' "$6" >"$t/h/WITHDRAWALS.txt"
  mkdir -p "$t/h/hybrid"
  printf 'root 1 sha256 %s\ninstaller sha256 %s\n' "$H" "$(printf '%s' "$H" | tr 0 4)" >"$t/h/hybrid/ROOTS.txt"
  printf 'wardensec-withdrawals 1\nend\n' >"$t/h/hybrid/WITHDRAWALS.txt"
  { printf 'installer_sha256\treleases\tsequences\tchain\tstatus\tdate\n'
    printf '%s\n' "$5" | sed -n 's/^installer sha256 //p' | while read -r ih; do
      printf '%s\tv0.1.0-alpha.1\t2\tclassical\tsuperseded\t-\n' "$ih"
    done
    printf '%s\tv0.1.0\t6\thybrid\tactive\t-\n' "$(printf '%s' "$H" | tr 0 4)"
  } >"$t/h/INSTALLERS.tsv"
  if sh "$here/check-record.sh" "$t/b" "$t/h" >/dev/null 2>&1; then got=ok; else got=refuse; fi
  [ "$got" = "$2" ] || { echo "FAIL: $1 (expected $2, got $got)"; fails=$((fails + 1)); }
}
W0=$(w) W1=$(w 4) W2=$(w 4 7)
case_ "unchanged" ok "$roots" "$W1" "$roots" "$W1"
case_ "first record" ok "$roots" - "$roots" "$W0"
case_ "append a withdrawal" ok "$roots" "$W1" "$roots" "$W2"
case_ "append an installer" ok "$roots" "$W1" "$roots
installer sha256 $(printf '%s' "$H" | tr 0 2)" "$W1"
case_ "delete a withdrawal" refuse "$roots" "$W2" "$roots" "$W1"
case_ "edit a withdrawal" refuse "$roots" "$W1" "$roots" "$(w 5)"
case_ "reorder withdrawals" refuse "$roots" "$W2" "$roots" "$(w 7 4)"
case_ "delete the file" refuse "$roots" "$W1" "$roots" -
case_ "line after end" refuse "$roots" "$W1" "$roots" "$W1
withdraw 7"
case_ "duplicate sequence" refuse "$roots" "$W1" "$roots" "$(w 4 4)"
case_ "leading zero" refuse "$roots" "$W0" "$roots" "$(w 04)"
case_ "unknown line" refuse "$roots" "$W0" "$roots" "wardensec-withdrawals 1
revoke 4
end"
case_ "CRLF" refuse "$roots" "$W0" "$roots" "$(printf 'wardensec-withdrawals 1\r\nend\r')"
case_ "missing end" refuse "$roots" "$W0" "$roots" "wardensec-withdrawals 1"
case_ "delete a root line" refuse "$roots" "$W1" "root 1 sha256 $H" "$W1"
case_ "edit a root line" refuse "$roots" "$W1" "root 1 sha256 $(printf '%s' "$H" | tr 0 3)
installer sha256 $(printf '%s' "$H" | tr 0 1)" "$W1"
# The hybrid record and the installer map: a fixed valid tree, one fault at a time.
H4=$(printf '%s' "$H" | tr 0 4) H5=$(printf '%s' "$H" | tr 0 5)
hyroots="root 1 sha256 $H
installer sha256 $H4"
instmap="installer_sha256	releases	sequences	chain	status	date
$(printf '%s' "$H" | tr 0 1)	v0.1.0-alpha.1	2	classical	superseded	-
$H4	v0.1.0	6	hybrid	active	-"
case2_() { # name expect mode
  rm -rf "$t/b" "$t/h" && mkdir -p "$t/b/hybrid" "$t/h/hybrid"
  printf '%s\n' "$roots" >"$t/b/ROOTS.txt" && printf '%s\n' "$W1" >"$t/b/WITHDRAWALS.txt"
  printf '%s\n' "$hyroots" >"$t/b/hybrid/ROOTS.txt" && printf 'wardensec-withdrawals 1\nend\n' >"$t/b/hybrid/WITHDRAWALS.txt"
  printf '%s\n' "$instmap" >"$t/b/INSTALLERS.tsv"
  cp -R "$t/b/." "$t/h/"
  case $3 in
    append-hybrid) printf 'installer sha256 %s\n' "$H5" >>"$t/h/hybrid/ROOTS.txt"
      printf '%s\tv0.1.1\t7\thybrid\tactive\t-\n' "$H5" >>"$t/h/INSTALLERS.tsv" ;;
    hybrid-delete-line) printf 'root 1 sha256 %s\n' "$H" >"$t/h/hybrid/ROOTS.txt" ;;
    hybrid-tamper) printf 'root 1 sha256 %s\ninstaller sha256 %s\n' "$H" "$(printf '%s' "$H" | tr 0 6)" >"$t/h/hybrid/ROOTS.txt" ;;
    hybrid-dup-seq) printf 'wardensec-withdrawals 1\nwithdraw 4\nwithdraw 4\nend\n' >"$t/h/hybrid/WITHDRAWALS.txt" ;;
    map-missing-row) grep -v "^$H4" "$t/b/INSTALLERS.tsv" >"$t/h/INSTALLERS.tsv" ;;
    map-bad-hash) sed "s/^$H4/${H4%?}x/" "$t/b/INSTALLERS.tsv" >"$t/h/INSTALLERS.tsv" ;;
    map-dup-row) cat "$t/b/INSTALLERS.tsv" >>"$t/h/INSTALLERS.tsv.tmp" && tail -n 1 "$t/b/INSTALLERS.tsv" >>"$t/h/INSTALLERS.tsv.tmp" && mv "$t/h/INSTALLERS.tsv.tmp" "$t/h/INSTALLERS.tsv" ;;
    map-delete-row) head -n 2 "$t/b/INSTALLERS.tsv" >"$t/h/INSTALLERS.tsv" ;;
    map-bad-status) sed 's/active/current/' "$t/b/INSTALLERS.tsv" >"$t/h/INSTALLERS.tsv" ;;
    map-bad-date) sed 's/\t-$/\t2026-13-40/' "$t/b/INSTALLERS.tsv" >"$t/h/INSTALLERS.tsv" ;;
  esac
  if sh "$here/check-record.sh" "$t/b" "$t/h" >/dev/null 2>&1; then got=ok; else got=refuse; fi
  [ "$got" = "$2" ] || { echo "FAIL: $1 (expected $2, got $got)"; fails=$((fails + 1)); }
}
case2_ "append a hybrid installer" ok append-hybrid
case2_ "delete a hybrid root line" refuse hybrid-delete-line
case2_ "tamper with a hybrid installer hash" refuse hybrid-tamper
case2_ "duplicate hybrid sequence" refuse hybrid-dup-seq
case2_ "installer missing from the map" refuse map-missing-row
case2_ "bad hash in the map" refuse map-bad-hash
case2_ "installer twice in the map" refuse map-dup-row
case2_ "delete a map row" refuse map-delete-row
case2_ "unknown status in the map" refuse map-bad-status
case2_ "impossible date in the map" refuse map-bad-date
[ "$fails" = 0 ] || exit 1
echo "check-record test: ok"
