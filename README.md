# Warden trust record

This repository is the public trust record for Warden, self-hosted security software for AWS and
Kubernetes. It lists the SHA-256 of every Warden installer we publish and of every root, the key
list the installer trusts, and the releases that are withdrawn.

The website at wardensec.ai serves the installer and the hash in the line that checks it. A
website that is no longer ours could serve a changed installer together with a matching hash.
Every check the installer makes runs inside the installer, so a changed copy could skip them all.
This record is kept on GitHub, apart from the website, so a change to the website does not change
it. Compare against this record before you run anything. Only the main branch is the record; any
other branch in this repository is not.

This record began on November 12, 2026. It covers two verification chains. The classical chain
signs its releases with Ed25519 keys and serves the alpha releases. The hybrid chain signs with
Ed25519 and ML-DSA-87 keys together, so a release is trusted only when both kinds of signature
check, and serves v0.1.0 and later. Each chain has its own root 1 and its own withdrawals file,
and neither chain's file stands in for the other's. The record is five files:

- `ROOTS.txt` lists the roots and the installers of both chains.
- `hybrid/ROOTS.txt` lists those of the hybrid chain again, on their own.
- `WITHDRAWALS.txt` lists the withdrawn releases of the classical chain.
- `hybrid/WITHDRAWALS.txt` lists the withdrawn releases of the hybrid chain.
- `INSTALLERS.tsv` maps every installer to the releases it was published with.

You compare the root and installer lines yourself, as shown below. No installer reads them: from
this repository an installer fetches only the withdrawals file of its own chain.

## What is in ROOTS.txt

One fact per line, in two shapes:

- `root <n> sha256 <hex>`: root `<n>` of a chain. Root 1 is the key list built into an
  installer; a root with a higher number is a later one.
- `installer sha256 <hex>`: an installer we published.

The file holds the lines of both chains. A line that `hybrid/ROOTS.txt` also holds belongs to the
hybrid chain, and every other line belongs to the classical chain. So the file holds two `root 1`
lines: the first line of the file is the classical root 1, and the hybrid root 1 is a later line.

Lines are only ever added, never changed or removed.

## What is in hybrid/ROOTS.txt and hybrid/WITHDRAWALS.txt

`hybrid/ROOTS.txt` holds the root and installer lines of the hybrid chain on their own, in the
two shapes above. Its first line is the hybrid root 1, and each of its lines is also in
`ROOTS.txt`. `hybrid/WITHDRAWALS.txt` holds the hybrid chain's withdrawals in the grammar of
`WITHDRAWALS.txt`. The hybrid installer reads `hybrid/WITHDRAWALS.txt` from an address fixed in
the installer, never the classical file. Lines in both files are only ever added, never changed
or removed.

## What is in INSTALLERS.tsv

A tab-separated table under the header `installer_sha256`, `release`, `sequence`, `chain`. A
row pairs an installer with one release it was published with: the installer's SHA-256, the
release, the release's sequence number in the signed release index of its chain, and the chain
(`classical` or `hybrid`). An installer published with two releases has two rows. Every
`installer` line in `ROOTS.txt` has a row here on its own chain, every row names an installer
listed there, and within a chain a sequence names one release and a release has one sequence.

A row holds only what stays true, so rows are only ever added, never changed or removed. The
table does not say which installer is current, and it does not say which release is withdrawn:
a release is withdrawn when its sequence number has a `withdraw` line in the withdrawals file of
its chain.

## What is in WITHDRAWALS.txt

A withdrawn release is one the installer never installs. The file starts with
`wardensec-withdrawals 1` and ends with `end`. Each line between them, `withdraw <seq>`, names a
release by its sequence number in the signed release index: one to nine digits, no leading zero,
each at most once. The file is printable ASCII with LF line endings, ends with a newline and is at
most 65,536 bytes. Any other line makes the installer stop.

Sequence 4, the release v0.1.0-alpha.3, was withdrawn on 2026-12-04, when v0.1.0-alpha.4
superseded it, so this file holds `withdraw 4`. The classical installer reads this file from
https://raw.githubusercontent.com/agent-labs-dev/warden-trust/main/WITHDRAWALS.txt, an address
fixed in the installer, over HTTPS with a valid certificate. It needs HTTP 200 and follows no
redirect. It never installs a release that this file or the signed index withdraws. It stops, with
`--now` too, and says to run the same command again later, when the signed index leaves out a
withdrawal listed here, or when this file cannot be read or is not well formed. It never goes on
with the index alone.

### Who can publish it, and what that proves

This file is not signed. A second origin and a second credential stand behind it: GitHub, and the
right to merge into `main` of this repository, which only its administrators at Agent Labs Inc.
hold, through a pull request. The release signing keys and the website's publishing credentials
give no right to change it.

So the installer installs a withdrawn release again only if both are true: what
raw.githubusercontent.com serves for this file lacks the line (someone merged its removal into
`main`, or controls how GitHub serves the file), and an index signed with the release keys lacks
it too. That is strictly more than the release keys alone. Whoever can change only this file can
add withdrawals or break the file, and either makes the installer stop, never install. Whoever
holds both credentials can still undo a withdrawal, and the history below shows it.

To withdraw a release, publish the signed index that withdraws it, then add its line here.

### Lines are only added

A new withdrawal goes immediately before `end`. No line of this file, of ROOTS.txt, of the two
files under `hybrid/` or of INSTALLERS.tsv is ever changed, moved or removed. The `record` check
(`tools/check-record.sh`) fails any pull request into `main`, and any push to it, that does so
in any of the five files. Its test (`tools/check-record.test.sh`) shows each such change refused,
one case for each rule, both by the check itself and by the workflow that runs it. That check
and the repository settings can be changed by an administrator, so they are not the proof. The
proof is the public history of `main`, which cannot be force-pushed or deleted: a line that was
ever on `main` and is gone shows there.

## Check the installer before you run it

Linux:

```sh
curl -fsSLo install.sh https://wardensec.ai/install
h=$(sha256sum < install.sh | cut -d' ' -f1)
curl -fsSL https://raw.githubusercontent.com/agent-labs-dev/warden-trust/main/ROOTS.txt \
  | grep -Fx "installer sha256 $h" || echo "NOT LISTED: do not run install.sh"
```

macOS:

```sh
curl -fsSLo install.sh https://wardensec.ai/install
h=$(shasum -a 256 < install.sh | cut -d' ' -f1)
curl -fsSL https://raw.githubusercontent.com/agent-labs-dev/warden-trust/main/ROOTS.txt \
  | grep -Fx "installer sha256 $h" || echo "NOT LISTED: do not run install.sh"
```

If the line prints, the file you hold is an installer we published.

Next, find the releases the installer was published with and the root 1 of its chain. In the
same shell, so that `$h` still holds the hash, save the five files of the record and look the
installer up in them:

```sh
record=https://raw.githubusercontent.com/agent-labs-dev/warden-trust/main
mkdir -p hybrid
for f in ROOTS.txt WITHDRAWALS.txt INSTALLERS.tsv hybrid/ROOTS.txt hybrid/WITHDRAWALS.txt; do
  curl -fsSLo "$f" "$record/$f" || echo "NOT FETCHED: $f"
done
awk -F '\t' -v h="$h" '$1 == h { print; n++ } END { exit !n }' INSTALLERS.tsv \
  || echo "NOT LISTED: do not run install.sh"
case $(awk -F '\t' -v h="$h" '$1 == h { print $4; exit }' INSTALLERS.tsv) in
  classical) grep -Fxq "installer sha256 $h" ROOTS.txt && head -n 1 ROOTS.txt ;;
  hybrid) grep -Fxq "installer sha256 $h" hybrid/ROOTS.txt && head -n 1 hybrid/ROOTS.txt ;;
  *) false ;;
esac || echo "NOT LISTED: do not run install.sh"
```

The first lines that print are the installer's rows in `INSTALLERS.tsv`: each names a release,
its sequence number and the chain. The last line is the `root 1` line of that chain. If
`NOT FETCHED` or `NOT LISTED` prints instead, stop. Then run the file you checked, not a new
download:

```sh
sh install.sh --root-sha256=<hex from the root 1 line that printed>
```

The installer stops with `ROOT_PIN` if its root 1 differs.

The pinned install line on wardensec.ai/docs/install carries a 64-character hash in
`echo "<hash> *install.sh"`. That line only checks the file against the website itself, so its
hash must also be one of the `installer` lines here.

The npm package `wardensec`, at the version the install page names, carries the same
`install.sh`, byte for byte. To check it (use `shasum -a 256` in place of `sha256sum` on macOS):

```sh
npm pack wardensec@<version>
tar -xOf wardensec-<version>.tgz package/install.sh | sha256sum
```

Use the exact version the install page names (the release name without its leading `v`). Never
use the bare package name or a tag such as `latest` or `alpha`: a tag can move to another
version. The hash must be one of the `installer` lines.

## Further checks (optional)

Root 1 and the roots kept after an install come from the installer you checked above. These
checks back up that check and never replace it.

Root 1 sits in the installer between the lines `cat <<'WD_ROOT_1'` and `WD_ROOT_1`. To hash it
from the file you downloaded (use `shasum -a 256` in place of `sha256sum` on macOS):

```sh
awk '/^WD_ROOT_1$/{f=0} f{print} /<<.WD_ROOT_1.$/{f=1}' install.sh | sha256sum
```

The result must equal the `root 1` line of the installer's chain, the line the lookup above
printed. Later roots are served at `https://wardensec.ai/releases/root/<n>.txt` for the classical
chain and at `https://wardensec.ai/releases/v1/root/<n>.txt` for the hybrid chain. Hash each
whole file with `sha256sum` and compare the result with the `root <n>` line of the same chain:
for the hybrid chain the one `hybrid/ROOTS.txt` holds, for the classical chain the one in
`ROOTS.txt` that `hybrid/ROOTS.txt` does not hold.

After an install, the installer keeps every root it used. This prints their hashes (use
`shasum -a 256` in place of `sha256sum` on macOS):

```sh
sha256sum "${XDG_DATA_HOME:-$HOME/.local/share}"/warden/trust/root-*.txt
```

## If anything differs

Do not run `install.sh`. If you already installed, do not run `warden setup`. If a line you
relied on is gone or has changed, do not install.

The website keeps a copy of ROOTS.txt at https://wardensec.ai/roots.txt. If the two differ, this
record wins: do not install.

Write to support@wardensec.ai with the hash you computed, the line you compared it with, and where
you downloaded the file. The security policy is at https://wardensec.ai/security#report; the
contact file is https://wardensec.ai/.well-known/security.txt.

## How this record changes

The main branch changes only through pull requests merged by the maintainers. Commits to main
must be signed; GitHub signs each merge. Force-pushes and deletion of main are blocked, so a line
removed later would still show in the public history. The first commit is the one GitHub made when
this repository was created; every change since has landed as a pull request. This record began
on 2026-11-12, when this repository replaced an earlier one of the same name; the lines of
ROOTS.txt were carried over unchanged.

## What this record does not prove

- It does not vouch for a copy of the installer from anywhere else. Only a file whose hash
  matches an `installer` line is covered.
- It does not say which installer is current. A listed line means the installer was published.
- It covers the `install.sh` inside the npm package, not the package's launcher that `npx` runs.
  To run only checked bytes, check `install.sh` as above and run it with `sh`.
- It is not the release signature check. The installer checks each release itself: each
  signature against the keys in the roots, and each file against its signed hash.
- A matching root hash read from the installer itself proves nothing on its own. A changed
  installer could carry the real root 1. The `installer` line is the check that counts.
