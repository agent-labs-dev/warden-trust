#!/bin/sh
# Checks the trust record in HEAD-DIR: the grammar of ROOTS.txt, WITHDRAWALS.txt, hybrid/ROOTS.txt,
# hybrid/WITHDRAWALS.txt and INSTALLERS.tsv, that the five files agree with each other, and that each only adds
# lines to the same file in BASE-DIR (a file missing from BASE-DIR is new). Reads only; prints the first fault.
# Usage: sh tools/check-record.sh BASE-DIR HEAD-DIR
set -eu
base=$1 head=$2
fail() { printf 'check-record: %s\n' "$1" >&2; exit 1; }

# Printable ASCII and LF only (and TAB when the second argument is "tab"), not empty, at most 65,536 bytes, a
# newline at the end.
text() {
  [ -f "$head/$1" ] || fail "$1 is missing."
  n=$(wc -c <"$head/$1" | tr -d ' ')
  [ "$n" -gt 0 ] && [ "$n" -le 65536 ] || fail "$1 is empty or over 65536 bytes."
  bytes='\n -~' named='printable ASCII and LF'
  [ "${2-}" != tab ] || bytes='\t\n -~' named='printable ASCII, TAB and LF'
  [ "$(LC_ALL=C tr -d "$bytes" <"$head/$1" | wc -c | tr -d ' ')" = 0 ] || fail "$1 has a byte other than $named."
  [ "$(tail -c 1 "$head/$1" | od -An -tx1 | tr -d ' \n')" = 0a ] || fail "$1 does not end with a newline."
}

# The base file without its last KEEP lines must be the first lines of the head file, byte for byte.
kept() {
  [ -f "$base/$1" ] || return 0
  n=$(($(wc -l <"$base/$1") - $2))
  [ "$(head -n "$n" "$base/$1" | od -An -tx1)" = "$(head -n "$n" "$head/$1" | od -An -tx1)" ] ||
    fail "$1 removes, changes or moves a line that $3. Lines are only added."
}

# A roots file: root and installer lines, a root 1 line first, no line twice.
roots() {
  text "$1"
  LC_ALL=C awk '
    NR == 1 && $0 !~ /^root 1 sha256 / { bad = 1 }
    !(NF == 4 && $1 == "root" && $2 ~ /^[1-9][0-9]*$/ && $3 == "sha256" && $4 ~ /^[0-9a-f]+$/ && length($4) == 64) &&
      !(NF == 3 && $1 == "installer" && $2 == "sha256" && $3 ~ /^[0-9a-f]+$/ && length($3) == 64) { bad = 1 }
    $0 ~ /^ | $|  / || seen[$0]++ { bad = 1 }
    END { exit bad }' "$head/$1" || fail "$1 has a line outside its grammar or a line twice."
  kept "$1" 0 "main has"
}

# A withdrawals file. The installers read theirs with this same grammar (src/install/install-next.sh on the
# website).
withdrawals() {
  text "$1"
  LC_ALL=C awk '
    NR == 1 { if ($0 != "wardensec-withdrawals 1") bad = 1; next }
    ended { bad = 1; next }
    $0 == "end" { ended = 1; next }
    $0 !~ /^withdraw [1-9][0-9]*$/ || length($2) > 9 || seen[$2]++ { bad = 1 }
    END { exit (bad || !ended) }' "$head/$1" || fail "$1 has a line outside its grammar or a sequence twice."
  kept "$1" 1 "main has before end"
}

# ROOTS.txt holds the lines of both chains. The hybrid chain also keeps its own record under hybrid/, in the
# same two grammars, and neither chain's withdrawals file stands in for the other's.
roots ROOTS.txt
withdrawals WITHDRAWALS.txt
roots hybrid/ROOTS.txt
withdrawals hybrid/WITHDRAWALS.txt

# INSTALLERS.tsv maps each installer to the releases it was published with: one row for an installer and a
# release. Within a chain a sequence names one release and a release has one sequence. A row is never changed,
# so it holds only what stays true: a withdrawal is recorded in the chain's withdrawals file, never here.
text INSTALLERS.tsv tab
m=$(LC_ALL=C awk -F '\t' '
  function stop(why) { print "line " NR " " why "."; bad = 1; exit }
  NR == 1 { if ($0 != "installer_sha256\trelease\tsequence\tchain") stop("is not the header"); next }
  NF != 4 { stop("does not have four columns") }
  $1 !~ /^[0-9a-f]+$/ || length($1) != 64 { stop("does not start with a SHA-256 in lowercase hex") }
  $2 !~ /^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9a-z][0-9a-z.-]*)?$/ { stop("does not name one release") }
  $3 !~ /^[1-9][0-9]*$/ || length($3) > 9 { stop("does not give one sequence") }
  $4 != "classical" && $4 != "hybrid" { stop("names a chain other than classical and hybrid") }
  seen[$0]++ { stop("is there twice") }
  ($4, $3) in release && release[$4, $3] != $2 { stop("gives a sequence of its chain to a second release") }
  ($4, $2) in sequence && sequence[$4, $2] != $3 { stop("gives a release of its chain a second sequence") }
  { release[$4, $3] = $2; sequence[$4, $2] = $3 }
  END { exit bad }' "$head/INSTALLERS.tsv") || fail "INSTALLERS.tsv $m"
kept INSTALLERS.tsv 0 "main has"

# The files agree. Every line of the hybrid chain is also in ROOTS.txt, so ROOTS.txt alone lists every
# installer: an installer line that hybrid/ROOTS.txt holds is on the hybrid chain, any other on the classical.
m=$(LC_ALL=C awk 'FNR == NR { top[$0] = 1; next } !($0 in top) { print; exit }' \
  "$head/ROOTS.txt" "$head/hybrid/ROOTS.txt")
[ -z "$m" ] || fail "hybrid/ROOTS.txt has a line that ROOTS.txt lacks: $m"

# Every installer the roots files list has a row on its chain, and every row names an installer they list.
m=$(LC_ALL=C awk '
  FNR == 1 { file++ }
  file == 1 && $1 == "installer" { hybrid[$3] = 1 }
  file == 2 && $1 == "installer" { chain[$3] = ($3 in hybrid) ? "hybrid" : "classical"; order[++count] = $3 }
  file == 3 && FNR > 1 {
    split($0, column, "\t")
    if (!(column[1] in chain)) { print "names installer " column[1] ", which no roots file lists."; bad = 1; exit }
    if (chain[column[1]] != column[4]) {
      print "puts installer " column[1] " on the " column[4] " chain, but the roots files put it on the " \
        chain[column[1]] " chain."
      bad = 1; exit
    }
    mapped[column[1]] = 1
  }
  END {
    if (bad) exit 1
    for (i = 1; i <= count; i++) if (!(order[i] in mapped)) {
      print "has no row for installer " order[i] ", which the roots files list."; exit 1
    }
  }' "$head/hybrid/ROOTS.txt" "$head/ROOTS.txt" "$head/INSTALLERS.tsv") || fail "INSTALLERS.tsv $m"
echo "check-record: ok"
