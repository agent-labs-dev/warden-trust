#!/bin/sh
# Shows that tools/check-record.sh passes a record that only gained lines and refuses everything else. Each case
# starts from one valid record, makes one change, and must get the exact answer named beside it: "ok", or the
# refusal of the one rule the change breaks. Every case is judged twice: by the checker on two directories, and
# by the step of .github/workflows/record.yml that takes the base files from git, so the workflow's answer is
# the checker's. Needs git; makes no commit.
# Usage: sh tools/check-record.test.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
cd "$t"
fails=0 cases=0
miss() { printf 'FAIL: %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$3"; fails=$((fails + 1)); }

# The workflow's own step, as written in record.yml, and a repository for it to read the base from.
awk '/^ +run: \|$/ { on = 1; next } on && /^          / { print substr($0, 11); next } on && !/^$/ { on = 0 }' \
  "$here/../.github/workflows/record.yml" >step.sh
grep -q 'check-record\.sh' step.sh || { echo "FAIL: record.yml has no step that runs the check"; exit 1; }
git init -q repo
workflow() { # b is the base tree (no base at all after first_push), h is the checkout
  (cd b && git --git-dir="$t/repo/.git" --work-tree=. add -A .)
  BASE=$(git --git-dir="$t/repo/.git" write-tree)
  [ -z "$first" ] || BASE=0000000000000000000000000000000000000000
  rm -rf runner && mkdir runner
  (cd h && GIT_DIR="$t/repo/.git" BASE=$BASE RUNNER_TEMP="$t/runner" sh -e "$t/step.sh" 2>&1)
}

# One valid record. ROOTS.txt holds both chains; A is a classical root, B a hybrid root, C a classical installer,
# D a hybrid installer, and N1 to N3 are hashes the record does not hold yet.
hex() { printf '%064d' "$1"; }
A1=$(hex 11) A2=$(hex 12) A3=$(hex 13) B1=$(hex 21) B2=$(hex 22) C1=$(hex 31) D1=$(hex 41)
N1=$(hex 91) N2=$(hex 92) N3=$(hex 93)
TAB=$(printf '\t')
row() { printf '%s\t%s\t%s\t%s' "$@"; }
good() {
  mkdir -p "$1/hybrid" "$1/tools" && cp "$here/check-record.sh" "$1/tools/check-record.sh"
  printf '%s\n' "root 1 sha256 $A1" "root 2 sha256 $A2" "installer sha256 $C1" "root 1 sha256 $B1" \
    "installer sha256 $D1" "root 2 sha256 $B2" "root 3 sha256 $A3" >"$1/ROOTS.txt"
  printf '%s\n' "wardensec-withdrawals 1" "withdraw 4" "withdraw 7" end >"$1/WITHDRAWALS.txt"
  printf '%s\n' "root 1 sha256 $B1" "installer sha256 $D1" "root 2 sha256 $B2" >"$1/hybrid/ROOTS.txt"
  printf '%s\n' "wardensec-withdrawals 1" "withdraw 6" "withdraw 8" end >"$1/hybrid/WITHDRAWALS.txt"
  printf '%s\n' "$(row installer_sha256 release sequence chain)" "$(row "$C1" v0.1.0-alpha.1 2 classical)" \
    "$(row "$C1" v0.1.0-alpha.2 3 classical)" "$(row "$D1" v0.1.0 6 hybrid)" "$(row "$D1" v0.1.1 7 hybrid)" \
    >"$1/INSTALLERS.tsv"
}
good g
fresh() { rm -rf b h && cp -R g b && cp -R g h && first=; }
first_push() { rm -rf b && mkdir b && first=1; }

# Changes to the checkout h. A file name is one of the five; a line is given without its newline.
add() { f=$1 && shift && printf '%s\n' "$@" >>"h/$f"; }                         # lines at the end
before_end() { f=$1 && shift && sed '$d' "h/$f" >x && printf '%s\n' "$@" end >>x && mv x "h/$f"; }
drop() { sed "$2d" "h/$1" >x && mv x "h/$1"; }                                  # line $2 removed
change() { awk -v n="$2" -v l="$3" 'NR == n { print l; next } { print }' "h/$1" >x && mv x "h/$1"; }
insert() { awk -v n="$2" -v l="$3" 'NR == n { print l } { print }' "h/$1" >x && mv x "h/$1"; }
swap() { awk -v n="$2" 'NR == n { held = $0; next } { print } NR == n + 1 { print held }' "h/$1" >x && mv x "h/$1"; }
fill() { # ROOTS.txt grown by valid root lines to exactly $1 bytes: 79 bytes with a one-digit number, 80 with two
  need=$(($1 - $(wc -c <h/ROOTS.txt)))
  awk -v wide=$((need % 79)) -v all=$((need / 79)) 'BEGIN {
    for (i = 1; i <= all; i++) printf "root %d sha256 %064d\n", (i <= wide ? 10 : 9), 1000 + i }' >>h/ROOTS.txt
  [ "$(wc -c <h/ROOTS.txt | tr -d ' ')" = "$1" ] || { echo "FAIL: fill did not reach $1 bytes"; exit 1; }
}
big() { # valid lines added to file $1 until it is over 65,536 bytes
  case $1 in
    *ROOTS.txt) awk 'BEGIN { for (i = 1; i <= 830; i++) printf "root 9 sha256 %064d\n", 1000 + i }' >>"h/$1" ;;
    *WITHDRAWALS.txt) sed '$d' "h/$1" >x && mv x "h/$1"
      awk 'BEGIN { for (i = 1; i <= 3500; i++) print "withdraw", 100000000 + i; print "end" }' >>"h/$1" ;;
    *) awk -v h="$C1" 'BEGIN { for (i = 1; i <= 800; i++) printf "%s\tv9.0.%d\t%d\tclassical\n", h, i, 1000 + i }' \
      >>"h/$1" ;;
  esac
}

expect() { # NAME WANT: WANT is "ok" or the refusal the checker must print
  cases=$((cases + 1))
  if [ "$2" = ok ]; then want="0 check-record: ok"; else want="1 check-record: $2"; fi
  got=$(sh "$here/check-record.sh" b h 2>&1) && got="0 $got" || got="$? $got"
  [ "$got" = "$want" ] || miss "$1" "$want" "$got"
  got=$(workflow) && got="0 $got" || got="$? $got"
  [ "$got" = "$want" ] || miss "$1 (through the workflow)" "$want" "$got"
}
removed() { # the refusal for a line of file $1 that is gone, changed or moved
  case $1 in
    *WITHDRAWALS.txt) echo "$1 removes, changes or moves a line that main has before end. Lines are only added." ;;
    *) echo "$1 removes, changes or moves a line that main has. Lines are only added." ;;
  esac
}
record="ROOTS.txt WITHDRAWALS.txt hybrid/ROOTS.txt hybrid/WITHDRAWALS.txt INSTALLERS.tsv"

# The files the checker holds to "lines are only added" are the five this test covers, found in the checker itself.
held=$(sed -n -e 's/^roots \([^ ]*\)$/\1/p' -e 's/^withdrawals \([^ ]*\)$/\1/p' -e 's/^kept \([^ ]*\) .*/\1/p' \
  "$here/check-record.sh" | tr '\n' ' ')
[ "$held" = "$record " ] ||
  miss "the checker holds these five files, and no other, to added lines only" "$record" "$held"

# What passes: no change, a first record, a file that is new, and lines added at the end.
fresh; expect "nothing changed" ok
fresh; rm -r b && mkdir b; expect "a first record: the base has none of the files" ok
fresh; first_push; expect "a first push: there is no base commit" ok
for f in $record; do
  fresh; rm "b/$f"; expect "$f: new, the base does not have it" ok
done
fresh; add ROOTS.txt "root 4 sha256 $N1"; expect "ROOTS.txt: a classical root added" ok
fresh; add ROOTS.txt "installer sha256 $N1"; add INSTALLERS.tsv "$(row "$N1" v0.1.0-alpha.3 4 classical)"
expect "a classical installer added with its row" ok
fresh; add ROOTS.txt "root 3 sha256 $N1"; add hybrid/ROOTS.txt "root 3 sha256 $N1"
expect "a hybrid root added to both roots files" ok
fresh; add ROOTS.txt "installer sha256 $N1"; add hybrid/ROOTS.txt "installer sha256 $N1"
add INSTALLERS.tsv "$(row "$N1" v0.1.2 8 hybrid)"; expect "a hybrid installer added with its row" ok
fresh; add INSTALLERS.tsv "$(row "$D1" v0.1.2 8 hybrid)"; expect "a later release of an installer already listed" ok
fresh; add ROOTS.txt "installer sha256 $N1"; add INSTALLERS.tsv "$(row "$N1" v0.1.0-alpha.2 3 classical)"
expect "a second installer for a release already listed" ok
fresh; add INSTALLERS.tsv "$(row "$D1" v0.2.0 2 hybrid)"; expect "a sequence the other chain also uses" ok
fresh; add INSTALLERS.tsv "$(row "$D1" v0.1.0-alpha.1 9 hybrid)"; expect "a release name the other chain also uses" ok
fresh; add INSTALLERS.tsv "$(row "$C1" v1.2.3-beta.2 123456789 classical)"; expect "a sequence of nine digits" ok
fresh; fill 65536; expect "ROOTS.txt: exactly 65,536 bytes" ok
fresh; fill 65537; expect "ROOTS.txt: 65,537 bytes" "ROOTS.txt is empty or over 65536 bytes."
for f in WITHDRAWALS.txt hybrid/WITHDRAWALS.txt; do
  fresh; before_end "$f" "withdraw 9"; expect "$f: a withdrawal added before end" ok
  fresh; before_end "$f" "withdraw 123456789"; expect "$f: a sequence of nine digits" ok
done

# Every file is text: there, not empty, at most 65,536 bytes, printable ASCII, a newline at the end. A line with
# a byte outside printable ASCII is outside the grammar too; the byte rule comes first and must be the one to
# answer. hybrid/ROOTS.txt cannot be too long with every line also in ROOTS.txt, so its long case leaves them out.
for f in $record; do
  fresh; rm "h/$f"; expect "$f: missing" "$f is missing."
  fresh; : >"h/$f"; expect "$f: empty" "$f is empty or over 65536 bytes."
  fresh; big "$f"; expect "$f: over 65,536 bytes" "$f is empty or over 65536 bytes."
  fresh; printf '%s' "$(cat "h/$f")" >x && mv x "h/$f"
  expect "$f: no newline at the end" "$f does not end with a newline."
  case $f in INSTALLERS.tsv) named="printable ASCII, TAB and LF" ;; *) named="printable ASCII and LF" ;; esac
  for byte in 'a carriage return:\r' 'a DEL byte:\177' 'a byte above ASCII:\351' 'a NUL byte:\000'; do
    fresh; printf "${byte#*:}\n" >>"h/$f"; expect "$f: ${byte%:*}" "$f has a byte other than $named."
  done
done
for f in ROOTS.txt WITHDRAWALS.txt hybrid/ROOTS.txt hybrid/WITHDRAWALS.txt; do
  fresh; add "$f" "root 9${TAB}sha256 $N1"; expect "$f: a tab" "$f has a byte other than printable ASCII and LF."
done

# The grammar of a roots file: one faulty line added at the end.
for f in ROOTS.txt hybrid/ROOTS.txt; do
  refusal="$f has a line outside its grammar or a line twice."
  while IFS='|' read -r name line <&3; do
    fresh; add "$f" "$line"; expect "$f: $name" "$refusal"
  done 3<<EOF
a root numbered zero|root 0 sha256 $N1
a root number with a leading zero|root 09 sha256 $N1
a root number that is not a number|root x sha256 $N1
a root hash one character short|root 9 sha256 ${N1%?}
a root hash one character long|root 9 sha256 ${N1}0
a root hash in capitals|root 9 sha256 ${N1%?}A
a root hash with a character outside hex|root 9 sha256 ${N1%?}g
a root line with a fifth word|root 9 sha256 $N1 x
a root line with another hash name|root 9 sha512 $N1
a root line under another first word|roots 9 sha256 $N1
a root line without its number|root sha256 $N1
an installer hash one character short|installer sha256 ${N1%?}
an installer hash one character long|installer sha256 ${N1}0
an installer hash in capitals|installer sha256 ${N1%?}A
an installer hash with a character outside hex|installer sha256 ${N1%?}g
an installer line with a fourth word|installer sha256 $N1 x
an installer line with another hash name|installer sha512 $N1
an installer line under another first word|installers sha256 $N1
a space before the line| root 9 sha256 $N1
a space after the line|root 9 sha256 $N1$(printf ' ')
two spaces between words|root 9  sha256 $N1
an empty line|
EOF
  fresh; add "$f" "$(sed -n 2p "h/$f")"; expect "$f: a line twice" "$refusal"
  fresh; rm "b/$f"; swap "$f" 1; expect "$f: the first line is not a root 1 line" "$refusal"
done

# The grammar of a withdrawals file.
for f in WITHDRAWALS.txt hybrid/WITHDRAWALS.txt; do
  refusal="$f has a line outside its grammar or a sequence twice."
  while IFS='|' read -r name line <&3; do
    fresh; before_end "$f" "$line"; expect "$f: $name" "$refusal"
  done 3<<EOF
another word than withdraw|revoke 9
a sequence of zero|withdraw 0
a sequence with a leading zero|withdraw 09
a sequence that is not a number|withdraw x
a sequence with a sign|withdraw -9
two sequences on a line|withdraw 9 10
a sequence of ten digits|withdraw 1234567890
withdraw without a sequence|withdraw
a space before the line| withdraw 9
a space after the line|withdraw 9$(printf ' ')
two spaces between words|withdraw  9
an empty line|
EOF
  fresh; before_end "$f" "$(sed -n 2p "h/$f")"; expect "$f: a sequence twice" "$refusal"
  fresh; add "$f" "withdraw 9"; expect "$f: a line after end" "$refusal"
  fresh; add "$f" end; expect "$f: end twice" "$refusal"
  fresh; drop "$f" '$'; expect "$f: no end" "$refusal"
  fresh; rm "b/$f"; change "$f" 1 "wardensec-withdrawals 2"; expect "$f: the header of another version" "$refusal"
  fresh; rm "b/$f"; drop "$f" 1; expect "$f: no header" "$refusal"
done

# The grammar of INSTALLERS.tsv: one faulty row added at the end, which is line 6.
while IFS='|' read -r name why line <&3; do
  fresh; add INSTALLERS.tsv "$line"; expect "INSTALLERS.tsv: $name" "INSTALLERS.tsv line 6 $why."
done 3<<EOF
a row of three columns|does not have four columns|$C1${TAB}v0.2.0${TAB}9
a row of five columns|does not have four columns|$(row "$C1" v0.2.0 9 classical)${TAB}x
a space in place of a tab|does not have four columns|$C1 v0.2.0${TAB}9${TAB}classical
an empty line|does not have four columns|
a hash one character short|does not start with a SHA-256 in lowercase hex|$(row "${C1%?}" v0.2.0 9 classical)
a hash one character long|does not start with a SHA-256 in lowercase hex|$(row "${C1}0" v0.2.0 9 classical)
a hash in capitals|does not start with a SHA-256 in lowercase hex|$(row "${C1%?}A" v0.2.0 9 classical)
a hash with a character outside hex|does not start with a SHA-256 in lowercase hex|$(row "${C1%?}g" v0.2.0 9 classical)
no hash|does not start with a SHA-256 in lowercase hex|$(row "" v0.2.0 9 classical)
a release without its v|does not name one release|$(row "$C1" 0.2.0 9 classical)
a release of two numbers|does not name one release|$(row "$C1" v0.2 9 classical)
a release of four numbers|does not name one release|$(row "$C1" v0.2.0.1 9 classical)
two releases in one row|does not name one release|$(row "$C1" v0.2.0,v0.2.1 9 classical)
a release with capitals|does not name one release|$(row "$C1" v0.2.0-Beta 9 classical)
a release that ends with a dash|does not name one release|$(row "$C1" v0.2.0- 9 classical)
a release with an underscore|does not name one release|$(row "$C1" v0.2.0_1 9 classical)
no release|does not name one release|$(row "$C1" "" 9 classical)
a sequence of zero|does not give one sequence|$(row "$C1" v0.2.0 0 classical)
a sequence with a leading zero|does not give one sequence|$(row "$C1" v0.2.0 09 classical)
a sequence that is not a number|does not give one sequence|$(row "$C1" v0.2.0 x classical)
two sequences in one row|does not give one sequence|$(row "$C1" v0.2.0 9,10 classical)
a sequence of ten digits|does not give one sequence|$(row "$C1" v0.2.0 1234567890 classical)
no sequence|does not give one sequence|$(row "$C1" v0.2.0 "" classical)
a chain of another name|names a chain other than classical and hybrid|$(row "$C1" v0.2.0 9 quantum)
a chain with a capital|names a chain other than classical and hybrid|$(row "$C1" v0.2.0 9 Classical)
no chain|names a chain other than classical and hybrid|$(row "$C1" v0.2.0 9 "")
a row twice|is there twice|$(row "$C1" v0.1.0-alpha.1 2 classical)
a sequence given to a second release|gives a sequence of its chain to a second release|$(row "$C1" v0.2.0 2 classical)
a release given a second sequence|gives a release of its chain a second sequence|$(row "$C1" v0.1.0-alpha.1 9 classical)
EOF
fresh; rm b/INSTALLERS.tsv; change INSTALLERS.tsv 1 "$(row installer_sha256 releases sequences chain)"
expect "INSTALLERS.tsv: a header with other column names" "INSTALLERS.tsv line 1 is not the header."
fresh; rm b/INSTALLERS.tsv; change INSTALLERS.tsv 1 "$(row installer_sha256 release sequence chain)${TAB}status"
expect "INSTALLERS.tsv: a header with a fifth column" "INSTALLERS.tsv line 1 is not the header."
fresh; rm b/INSTALLERS.tsv; drop INSTALLERS.tsv 1
expect "INSTALLERS.tsv: no header" "INSTALLERS.tsv line 1 is not the header."

# Lines are only added. Each change leaves the file inside its grammar and the five files in agreement, so only
# this rule can refuse it: a line removed, changed, moved, or put in before the last one.
fresh; drop ROOTS.txt 2; expect "ROOTS.txt: a line removed" "$(removed ROOTS.txt)"
fresh; drop ROOTS.txt '$'; expect "ROOTS.txt: the last line removed" "$(removed ROOTS.txt)"
fresh; change ROOTS.txt 1 "root 1 sha256 $N1"; expect "ROOTS.txt: the first line changed" "$(removed ROOTS.txt)"
fresh; change ROOTS.txt 2 "root 2 sha256 $N1"; expect "ROOTS.txt: a line changed" "$(removed ROOTS.txt)"
fresh; change ROOTS.txt 7 "root 3 sha256 $N1"; expect "ROOTS.txt: the last line changed" "$(removed ROOTS.txt)"
fresh; swap ROOTS.txt 2; expect "ROOTS.txt: two lines trade places" "$(removed ROOTS.txt)"
fresh; insert ROOTS.txt 7 "root 4 sha256 $N1"; expect "ROOTS.txt: a line put in before the last" "$(removed ROOTS.txt)"
fresh; drop hybrid/ROOTS.txt '$'; expect "hybrid/ROOTS.txt: the last line removed" "$(removed hybrid/ROOTS.txt)"
fresh; add ROOTS.txt "root 1 sha256 $N1"; change hybrid/ROOTS.txt 1 "root 1 sha256 $N1"
expect "hybrid/ROOTS.txt: the first line changed" "$(removed hybrid/ROOTS.txt)"
fresh; add ROOTS.txt "root 2 sha256 $N1"; change hybrid/ROOTS.txt 3 "root 2 sha256 $N1"
expect "hybrid/ROOTS.txt: the last line changed" "$(removed hybrid/ROOTS.txt)"
fresh; swap hybrid/ROOTS.txt 2; expect "hybrid/ROOTS.txt: two lines trade places" "$(removed hybrid/ROOTS.txt)"
fresh; add ROOTS.txt "root 3 sha256 $N1"; insert hybrid/ROOTS.txt 3 "root 3 sha256 $N1"
expect "hybrid/ROOTS.txt: a line put in before the last" "$(removed hybrid/ROOTS.txt)"
for f in WITHDRAWALS.txt hybrid/WITHDRAWALS.txt; do
  fresh; drop "$f" 2; expect "$f: a withdrawal removed" "$(removed "$f")"
  fresh; drop "$f" 3; expect "$f: the last withdrawal removed" "$(removed "$f")"
  fresh; change "$f" 2 "withdraw 5"; expect "$f: a withdrawal changed" "$(removed "$f")"
  fresh; change "$f" 3 "withdraw 5"; expect "$f: the last withdrawal changed" "$(removed "$f")"
  fresh; swap "$f" 2; expect "$f: two withdrawals trade places" "$(removed "$f")"
  fresh; insert "$f" 3 "withdraw 5"; expect "$f: a withdrawal put in before the last" "$(removed "$f")"
done
fresh; drop INSTALLERS.tsv 2; expect "INSTALLERS.tsv: a row removed" "$(removed INSTALLERS.tsv)"
fresh; drop INSTALLERS.tsv '$'; expect "INSTALLERS.tsv: the last row removed" "$(removed INSTALLERS.tsv)"
fresh; change INSTALLERS.tsv 2 "$(row "$C1" v0.1.0-alpha.9 9 classical)"
expect "INSTALLERS.tsv: a row changed" "$(removed INSTALLERS.tsv)"
fresh; change INSTALLERS.tsv 5 "$(row "$D1" v0.1.2 8 hybrid)"
expect "INSTALLERS.tsv: the last row changed" "$(removed INSTALLERS.tsv)"
fresh; swap INSTALLERS.tsv 2; expect "INSTALLERS.tsv: two rows trade places" "$(removed INSTALLERS.tsv)"
fresh; insert INSTALLERS.tsv 5 "$(row "$C1" v0.1.0-alpha.3 4 classical)"
expect "INSTALLERS.tsv: a row put in before the last" "$(removed INSTALLERS.tsv)"

# The workflow judges a change by the checker of the base, never by the one the change brings.
fresh; drop ROOTS.txt 2; echo 'echo "check-record: ok"' >h/tools/check-record.sh
expect "a change that also replaces the checker" "$(removed ROOTS.txt)"

# The five files agree with each other.
fresh; add hybrid/ROOTS.txt "root 3 sha256 $N1"
expect "a hybrid root that ROOTS.txt lacks" "hybrid/ROOTS.txt has a line that ROOTS.txt lacks: root 3 sha256 $N1"
fresh; add hybrid/ROOTS.txt "installer sha256 $N1"; add INSTALLERS.tsv "$(row "$N1" v0.1.2 8 hybrid)"
expect "a hybrid installer that ROOTS.txt lacks" \
  "hybrid/ROOTS.txt has a line that ROOTS.txt lacks: installer sha256 $N1"
fresh; add ROOTS.txt "installer sha256 $N1"
expect "a classical installer without a row" "INSTALLERS.tsv has no row for installer $N1, which the roots files list."
fresh; add ROOTS.txt "installer sha256 $N1"; add hybrid/ROOTS.txt "installer sha256 $N1"
expect "a hybrid installer without a row" "INSTALLERS.tsv has no row for installer $N1, which the roots files list."
fresh; add INSTALLERS.tsv "$(row "$N1" v0.2.0 9 classical)"
expect "a classical row for an installer in no roots file" \
  "INSTALLERS.tsv names installer $N1, which no roots file lists."
fresh; add INSTALLERS.tsv "$(row "$N1" v0.2.0 9 hybrid)"
expect "a hybrid row for an installer in no roots file" "INSTALLERS.tsv names installer $N1, which no roots file lists."
fresh; add INSTALLERS.tsv "$(row "$D1" v0.2.0 9 classical)"
expect "a classical row for a hybrid installer" \
  "INSTALLERS.tsv puts installer $D1 on the classical chain, but the roots files put it on the hybrid chain."
fresh; add INSTALLERS.tsv "$(row "$C1" v0.2.0 9 hybrid)"
expect "a hybrid row for a classical installer" \
  "INSTALLERS.tsv puts installer $C1 on the hybrid chain, but the roots files put it on the classical chain."
fresh; add ROOTS.txt "installer sha256 $N1" "installer sha256 $N2" "installer sha256 $N3"
add INSTALLERS.tsv "$(row "$N1" v0.2.0 9 classical)" "$(row "$N3" v0.2.1 10 classical)"
expect "the one installer of three without a row" \
  "INSTALLERS.tsv has no row for installer $N2, which the roots files list."

[ "$fails" = 0 ] || { echo "check-record test: $fails of $cases cases failed"; exit 1; }
echo "check-record test: ok ($cases cases, each on directories and through the workflow)"
