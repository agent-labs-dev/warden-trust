#!/bin/sh
# Checks the trust record: the grammar of ROOTS.txt and WITHDRAWALS.txt in HEAD-DIR, and that they only add lines
# to the same files in BASE-DIR (a file missing from BASE-DIR is new). Reads only; prints the first fault.
# Usage: sh tools/check-record.sh BASE-DIR HEAD-DIR
set -eu
base=$1 head=$2
fail() { printf 'check-record: %s\n' "$1" >&2; exit 1; }

# Printable ASCII and LF only, not empty, at most 65,536 bytes, a newline at the end.
text() {
  [ -f "$head/$1" ] || fail "$1 is missing."
  n=$(wc -c <"$head/$1" | tr -d ' ')
  [ "$n" -gt 0 ] && [ "$n" -le 65536 ] || fail "$1 is empty or over 65536 bytes."
  [ "$(LC_ALL=C tr -d '\n -~' <"$head/$1" | wc -c | tr -d ' ')" = 0 ] || fail "$1 has a byte other than printable ASCII and LF."
  [ "$(tail -c 1 "$head/$1" | od -An -tx1 | tr -d ' \n')" = 0a ] || fail "$1 does not end with a newline."
}

# The base file without its last KEEP lines must be the first lines of the head file, byte for byte.
kept() {
  [ -f "$base/$1" ] || return 0
  n=$(($(wc -l <"$base/$1") - $2))
  [ "$(head -n "$n" "$base/$1" | od -An -tx1)" = "$(head -n "$n" "$head/$1" | od -An -tx1)" ] ||
    fail "$1 removes, changes or moves a line that $3. Lines are only added."
}

text ROOTS.txt
LC_ALL=C awk '
  NR == 1 && $0 !~ /^root 1 sha256 / { bad = 1 }
  !(NF == 4 && $1 == "root" && $2 ~ /^[1-9][0-9]*$/ && $3 == "sha256" && $4 ~ /^[0-9a-f]+$/ && length($4) == 64) &&
    !(NF == 3 && $1 == "installer" && $2 == "sha256" && $3 ~ /^[0-9a-f]+$/ && length($3) == 64) { bad = 1 }
  $0 ~ /^ | $|  / || seen[$0]++ { bad = 1 }
  END { exit bad }' "$head/ROOTS.txt" || fail "ROOTS.txt has a line outside its grammar or a line twice."
kept ROOTS.txt 0 "main has"

# The installer reads WITHDRAWALS.txt with this same grammar (src/install/install-next.sh on the website).
text WITHDRAWALS.txt
LC_ALL=C awk '
  NR == 1 { if ($0 != "wardensec-withdrawals 1") bad = 1; next }
  ended { bad = 1; next }
  $0 == "end" { ended = 1; next }
  $0 !~ /^withdraw [1-9][0-9]*$/ || length($2) > 9 || seen[$2]++ { bad = 1 }
  END { exit (bad || !ended) }' "$head/WITHDRAWALS.txt" || fail "WITHDRAWALS.txt has a line outside its grammar or a sequence twice."
kept WITHDRAWALS.txt 1 "main has before end"

# The hybrid chain keeps its own record under hybrid/. Its grammar is the same as the classical
# chain's, and neither file stands in for the other.
text hybrid/ROOTS.txt
LC_ALL=C awk '
  NR == 1 && $0 !~ /^root 1 sha256 / { bad = 1 }
  !(NF == 4 && $1 == "root" && $2 ~ /^[1-9][0-9]*$/ && $3 == "sha256" && $4 ~ /^[0-9a-f]+$/ && length($4) == 64) &&
    !(NF == 3 && $1 == "installer" && $2 == "sha256" && $3 ~ /^[0-9a-f]+$/ && length($3) == 64) { bad = 1 }
  $0 ~ /^ | $|  / || seen[$0]++ { bad = 1 }
  END { exit bad }' "$head/hybrid/ROOTS.txt" || fail "hybrid/ROOTS.txt has a line outside its grammar or a line twice."
kept hybrid/ROOTS.txt 0 "main has"

text hybrid/WITHDRAWALS.txt
LC_ALL=C awk '
  NR == 1 { if ($0 != "wardensec-withdrawals 1") bad = 1; next }
  ended { bad = 1; next }
  $0 == "end" { ended = 1; next }
  $0 !~ /^withdraw [1-9][0-9]*$/ || length($2) > 9 || seen[$2]++ { bad = 1 }
  END { exit (bad || !ended) }' "$head/hybrid/WITHDRAWALS.txt" || fail "hybrid/WITHDRAWALS.txt has a line outside its grammar or a sequence twice."
kept hybrid/WITHDRAWALS.txt 1 "main has before end"

# INSTALLERS.tsv maps every published installer hash to its releases. Printable ASCII, TAB and
# LF only, not empty, at most 65,536 bytes, a newline at the end.
[ -f "$head/INSTALLERS.tsv" ] || fail "INSTALLERS.tsv is missing."
n=$(wc -c <"$head/INSTALLERS.tsv" | tr -d ' ')
[ "$n" -gt 0 ] && [ "$n" -le 65536 ] || fail "INSTALLERS.tsv is empty or over 65536 bytes."
[ "$(LC_ALL=C tr -d '\t\n -~' <"$head/INSTALLERS.tsv" | wc -c | tr -d ' ')" = 0 ] || fail "INSTALLERS.tsv has a byte other than printable ASCII, TAB and LF."
[ "$(tail -c 1 "$head/INSTALLERS.tsv" | od -An -tx1 | tr -d ' \n')" = 0a ] || fail "INSTALLERS.tsv does not end with a newline."
LC_ALL=C awk -F '\t' '
  NR == 1 { if ($0 != "installer_sha256\treleases\tsequences\tchain\tstatus\tdate") bad = 1; next }
  NF != 6 { bad = 1; next }
  $1 !~ /^[0-9a-f]+$/ || length($1) != 64 || seen[$1]++ { bad = 1 }
  $2 !~ /^v[0-9A-Za-z.-]+(,v[0-9A-Za-z.-]+)*$/ { bad = 1 }
  $3 !~ /^[1-9][0-9]*(,[1-9][0-9]*)*$/ { bad = 1 }
  $4 != "classical" && $4 != "hybrid" { bad = 1 }
  $5 != "superseded" && $5 != "withdrawn" && $5 != "active" { bad = 1 }
  $6 != "-" && $6 !~ /^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$/ { bad = 1 }
  END { exit (bad || NR < 2) }' "$head/INSTALLERS.tsv" || fail "INSTALLERS.tsv has a line outside its grammar or an installer twice."
kept INSTALLERS.tsv 0 "main has"

# Every installer hash the record lists, on either chain, is mapped in INSTALLERS.tsv.
for h in $(sed -n 's/^installer sha256 //p' "$head/ROOTS.txt" "$head/hybrid/ROOTS.txt"); do
  grep -q "^$h$(printf '\t')" "$head/INSTALLERS.tsv" ||
    fail "INSTALLERS.tsv does not list installer $h from the roots files."
done
echo "check-record: ok"
