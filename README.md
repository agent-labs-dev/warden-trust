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
check, and serves v0.1.0 and later. Each chain has its own root 1 and its own withdrawal record,
and neither stands in for the other: `ROOTS.txt` and `WITHDRAWALS.txt` are the classical chain's
record together with the root and installer lines the hybrid installer checks, and the files
under `hybrid/` are the hybrid chain's own record. `INSTALLERS.tsv` maps every installer hash
in either roots file to the releases it serves.

## What is in ROOTS.txt

One fact per line, in three shapes:

- `root 1 sha256 <hex>`: a root 1, the key list built into an installer. This file holds two
  such lines, one for each chain: the first line is the classical root 1 and never changes, and
  a later line is the hybrid root 1. An installer checks the line of its own chain.
- `root <n> sha256 <hex>`: a later root.
- `installer sha256 <hex>`: an installer we published.

Lines are only ever added, never changed or removed.

## What is in hybrid/ROOTS.txt and hybrid/WITHDRAWALS.txt

The hybrid chain keeps the same two shapes under `hybrid/`. `hybrid/ROOTS.txt` holds the hybrid
root 1 and the installers of the hybrid chain. `hybrid/WITHDRAWALS.txt` holds the hybrid
chain's withdrawals in the same grammar as `WITHDRAWALS.txt`. The hybrid installer reads
`hybrid/WITHDRAWALS.txt` from an address fixed in the installer, never the classical file.
Lines in both files are only ever added, never changed or removed.

## What is in INSTALLERS.tsv

One row per installer we published, tab-separated, under the header
`installer_sha256`, `releases`, `sequences`, `chain`, `status`, `date`. A row names the
installer's SHA-256, the releases it serves, their sequence numbers in the signed release
index, the chain it belongs to (`classical` or `hybrid`), and its status: `superseded` when a
later installer replaced it, `withdrawn` when its release was withdrawn, or `active` for the
current installer. The date is the day that status took effect; a dash means the status takes
effect when the row is published, and the public history of this file gives that day. Every
`installer` hash in `ROOTS.txt` and in `hybrid/ROOTS.txt` has a row here. Rows are only ever
added, never changed or removed.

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

A new withdrawal goes immediately before `end`. No line of this file, of ROOTS.txt, of the
files under `hybrid/`, or of INSTALLERS.tsv is ever changed, moved or removed. The `record` check (`tools/check-record.sh`) fails any pull request
into `main`, and any push to it, that does so, and its test (`tools/check-record.test.sh`) shows
each case refused. That check and the repository settings can be changed by an administrator, so
they are not the proof. The proof is the public history of `main`, which cannot be force-pushed
or deleted: a line that was ever on `main` and is gone shows there.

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

If the line prints, the file you hold is an installer we published. Then run the file you
checked, not a new download:

```sh
sh install.sh --root-sha256=<hex from the root 1 line of your installer's chain>
```

The root 1 line of the classical chain is the first line of ROOTS.txt; the hybrid chain's
root 1 line is the one `hybrid/ROOTS.txt` holds. The installer stops with `ROOT_PIN` if its
root 1 differs.

To check the map and the hybrid record, fetch all five files from the same address and check
that the installer's hash has a row and that the hybrid root matches:

```sh
for f in ROOTS.txt WITHDRAWALS.txt INSTALLERS.tsv hybrid/ROOTS.txt hybrid/WITHDRAWALS.txt; do
  curl -fsSL "https://raw.githubusercontent.com/agent-labs-dev/warden-trust/main/$f"
done
grep -Fx "root 1 sha256 $(sed -n 's/^root 1 sha256 //p' hybrid/ROOTS.txt | head -n 1)" ROOTS.txt
cut -f1 INSTALLERS.tsv | grep -Fx "$h"
```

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

The result must equal the `root 1` line. Later roots are served at
`https://wardensec.ai/releases/root/<n>.txt`. Hash each the same way and compare it with its
`root <n>` line.

After an install, the installer keeps every root it used. This prints their hashes (use
`shasum -a 256` in place of `sha256sum` on macOS):

```sh
sha256sum "${XDG_DATA_HOME:-$HOME/.local/share}"/warden/trust/root-*.txt
```

## If anything differs

Do not run `install.sh`. If you already installed, do not run `warden setup`. If a line you
relied on is gone or has changed, do not install.

The website keeps a copy of this file at https://wardensec.ai/roots.txt. If the two differ, this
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
