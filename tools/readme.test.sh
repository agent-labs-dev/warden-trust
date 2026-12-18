#!/bin/sh
# Runs the commands of README.md that check an installer, as written, in an empty directory. curl is replaced by
# a stand-in that serves a small valid record and an installer from disk, so nothing is fetched. Shows what a
# reader sees for an installer of each chain, for one the record does not list, for a record whose files do not
# agree, and when a file cannot be fetched.
# Usage: sh tools/readme.test.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
cd "$t"
fails=0
miss() { printf 'FAIL: %s\n  expected: %s\n  got:      %s\n' "$1" "$2" "$3"; fails=$((fails + 1)); }

# The README's sh blocks, one file each, and the four this test runs.
awk '/^```sh$/ { n++; on = 1; next } /^```$/ { on = 0 } on { print >(dir "/block-" n) }' dir="$t" \
  "$here/../README.md"
block() { # NAME WORDS: the one block that holds WORDS
  found=$(grep -l -e "$2" block-* || true)
  [ -n "$found" ] && [ "$(echo "$found" | wc -l)" -eq 1 ] ||
    { echo "FAIL: README.md has no single block for $1"; exit 1; }
  echo "$found"
}
linux=$(block "the Linux download" 'sha256sum < install.sh')
macos=$(block "the macOS download" 'shasum -a 256 < install.sh')
lookup=$(block "the lookup in the five files" 'INSTALLERS.tsv')
root1=$(block "the hash of root 1" 'WD_ROOT_1')

mkdir bin served
cat >bin/curl <<'EOF'
#!/bin/sh
# Stands in for curl: "-fsSL URL" writes to standard output, "-fsSLo FILE URL" to FILE; a file not served is 22.
out=
while [ $# -gt 1 ]; do
  case $1 in -fsSLo) out=$2 && shift 2 ;; -fsSL) shift ;; *) echo "stand-in curl: unexpected $1" >&2; exit 2 ;; esac
done
case $1 in
  https://wardensec.ai/install) src=$SERVED/install.sh ;;
  https://raw.githubusercontent.com/agent-labs-dev/warden-trust/main/*) src=$SERVED/record/${1#*/main/} ;;
  *) echo "stand-in curl: unexpected address $1" >&2; exit 2 ;;
esac
[ -f "$src" ] || exit 22
if [ -n "$out" ]; then cat "$src" >"$out"; else cat "$src"; fi
EOF
chmod +x bin/curl

# Two installers that carry a root 1 the way the real one does, a third the record does not list, and a record
# that lists the first two. The checker must accept the record.
installer() { printf '%s\n' '#!/bin/sh' "in_root1() {" "  cat <<'WD_ROOT_1'" "$1" WD_ROOT_1 "}" >"served/$2"; }
sha() { sha256sum <"$1" | cut -d' ' -f1; }
installer "a classical root 1" classical.sh && installer "a hybrid root 1" hybrid.sh && installer "another" unlisted.sh
classical=$(sha served/classical.sh) hybrid=$(sha served/hybrid.sh)
classical_root=$(printf 'a classical root 1\n' | sha256sum | cut -d' ' -f1)
hybrid_root=$(printf 'a hybrid root 1\n' | sha256sum | cut -d' ' -f1)
record() {
  rm -rf served/record && mkdir -p served/record/hybrid
  printf '%s\n' "root 1 sha256 $classical_root" "installer sha256 $classical" "root 1 sha256 $hybrid_root" \
    "installer sha256 $hybrid" >served/record/ROOTS.txt
  printf '%s\n' "root 1 sha256 $hybrid_root" "installer sha256 $hybrid" >served/record/hybrid/ROOTS.txt
  printf '%s\n' "wardensec-withdrawals 1" "withdraw 4" end >served/record/WITHDRAWALS.txt
  printf '%s\n' "wardensec-withdrawals 1" end >served/record/hybrid/WITHDRAWALS.txt
  printf '%s\t%s\t%s\t%s\n' installer_sha256 release sequence chain "$classical" v0.1.0-alpha.1 2 classical \
    "$classical" v0.1.0-alpha.2 3 classical "$hybrid" v0.1.0 6 hybrid >served/record/INSTALLERS.tsv
}
record && mkdir none
[ "$(sh "$here/check-record.sh" none served/record)" = "check-record: ok" ] ||
  { echo "FAIL: the record of this test"; exit 1; }

reader() { # NAME INSTALLER DOWNLOAD-BLOCK WANT: what a reader sees who pastes the blocks into one shell
  cp "served/$2" served/install.sh && rm -rf work && mkdir work
  cat "$3" "$lookup" "$root1" >script
  got=$(cd work && SERVED="$t/served" PATH="$t/bin:$PATH" sh "$t/script" 2>/dev/null) || true
  [ "$got" = "$4" ] || miss "$1" "$4" "$got"
}
TAB=$(printf '\t')
classical_sees="installer sha256 $classical
$classical${TAB}v0.1.0-alpha.1${TAB}2${TAB}classical
$classical${TAB}v0.1.0-alpha.2${TAB}3${TAB}classical
root 1 sha256 $classical_root
$classical_root  -"
hybrid_sees="installer sha256 $hybrid
$hybrid${TAB}v0.1.0${TAB}6${TAB}hybrid
root 1 sha256 $hybrid_root
$hybrid_root  -"
unlisted="NOT LISTED: do not run install.sh"
for os in Linux macOS; do
  case $os in Linux) download=$linux ;; *) download=$macos ;; esac
  record
  reader "a classical installer ($os)" classical.sh "$download" "$classical_sees"
  reader "a hybrid installer ($os)" hybrid.sh "$download" "$hybrid_sees"
  reader "an installer the record does not list ($os)" unlisted.sh "$download" "$unlisted
$unlisted
$unlisted
$(printf 'another\n' | sha256sum)"
  sed 2d served/record/hybrid/ROOTS.txt >x && mv x served/record/hybrid/ROOTS.txt
  reader "a hybrid installer that hybrid/ROOTS.txt does not list ($os)" hybrid.sh "$download" "installer sha256 $hybrid
$hybrid${TAB}v0.1.0${TAB}6${TAB}hybrid
$unlisted
$hybrid_root  -"
  record && sed 2d served/record/ROOTS.txt >x && mv x served/record/ROOTS.txt
  reader "a classical installer that ROOTS.txt does not list ($os)" classical.sh "$download" "$unlisted
$classical${TAB}v0.1.0-alpha.1${TAB}2${TAB}classical
$classical${TAB}v0.1.0-alpha.2${TAB}3${TAB}classical
$unlisted
$classical_root  -"
  record && rm served/record/hybrid/ROOTS.txt
  reader "a hybrid installer, hybrid/ROOTS.txt not fetched ($os)" hybrid.sh "$download" "installer sha256 $hybrid
NOT FETCHED: hybrid/ROOTS.txt
$hybrid${TAB}v0.1.0${TAB}6${TAB}hybrid
$unlisted
$hybrid_root  -"
  rm -r served/record
  reader "a classical installer, nothing fetched ($os)" classical.sh "$download" "$unlisted
NOT FETCHED: ROOTS.txt
NOT FETCHED: WITHDRAWALS.txt
NOT FETCHED: INSTALLERS.tsv
NOT FETCHED: hybrid/ROOTS.txt
NOT FETCHED: hybrid/WITHDRAWALS.txt
$unlisted
$unlisted
$classical_root  -"
done

[ "$fails" = 0 ] || { echo "readme test: $fails cases failed"; exit 1; }
echo "readme test: ok"
