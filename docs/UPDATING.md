# How updates are trusted

`sdvctl update` (and CONTROL DECK's *Install*) is the most security-sensitive part
of SANDEVISTAN: it downloads code and runs it as you. This page lists what it
checks, what that protects against, what it doesn't, and what happens if the release
key ever changes. The code is `lib/sdv/update.py`, and its tests are
`tests/test_update.py` and section 7c of `tests/install-sandbox.sh`.

## The short version

- A release installs only if its checksum file carries a valid signature from a key
  listed in the `release-signers` file **of the version you already have**. The
  current key is `SHA256:KUBdheBbeR88PElRaURJvmYsgyXTQaNzb1l2g3FlGVQ`.
- That signature is made by hand, on the maintainer's own machine, with a
  passphrase-protected key that never goes near GitHub or CI.
- GitHub only carries the files. Someone who could change a release's files on GitHub
  still couldn't produce that signature, so the update would be refused and nothing
  would change.

## What a release is

| asset | what it is |
|---|---|
| `sandevistan-X.Y.Z.tar.gz` | `git archive` of the tag `vX.Y.Z`, without tests and tooling (`.gitattributes`). Reproducible: the same tag gives the same bytes. |
| `sandevistan-X.Y.Z.SHA256SUMS` | its SHA-256, one line, naming the versioned file |
| `sandevistan-X.Y.Z.SHA256SUMS.sig` | `ssh-keygen -Y sign` of that file, namespace `sandevistan-release` |

GitHub also stores a **build-provenance attestation** for the archive (Sigstore,
made by `.github/workflows/release.yml`). The maintainer checks it before signing
(`tools/verify-draft.sh`). The updater itself doesn't check it, because that would
need `gh` and a network trust root on every machine. The SSH signature is the
authority on users' machines. The attestation is the maintainer's evidence that the
bytes they sign were built from the tagged commit.

## What `sdvctl update` checks, in order

1. **Where.** It talks only to `api.github.com`, `github.com` and GitHub's download
   hosts, over HTTPS with certificate verification. Every redirect is checked against
   the same list. It sends no credentials, and nothing about you beyond what any
   HTTPS request carries.
2. **Which release.** It considers only tags shaped exactly like `vMAJOR.MINOR.PATCH`,
   marked as neither draft nor prerelease (real booleans, not strings). Of those it
   takes the newest, and only if it is **newer than what is installed**. Download
   links must be this repository's own release URLs. Malformed entries are skipped,
   and a response that isn't a release list is refused. Response sizes are capped.
3. **Your consent.** It shows the notes as inert text (escape and bidi characters
   removed) and the installer's own `--dry-run` plan, then asks. CONTROL DECK's
   confirm step passes `--version X.Y.Z`. If the latest release changed in the
   meantime, the update is refused.
4. **The signature.** `ssh-keygen -Y verify` checks the checksum file against
   `release-signers`, with principal and namespace `sandevistan-release`. The signers
   file is parsed strictly: every non-comment line must be exactly
   `sandevistan-release namespaces="sandevistan-release" ssh-ed25519 <key>`. Any
   other line (a wildcard principal, a missing namespace restriction, a
   `cert-authority`, another key type) makes the whole file untrusted, so a bad edit
   can't widen what is accepted.
5. **The bytes.** The archive's size must match the release listing. Its SHA-256 must
   match the signed line for `sandevistan-X.Y.Z.tar.gz`, and that line must appear
   exactly once. The file name carries the version, so an older signed release can't
   be passed off as a newer one (tested: `test_older_signed_release_cannot_pose_as_newer`).
6. **The contents.** Entries are checked one by one while the index is read, before
   anything is written:
   - only plain files and folders, under one `sandevistan-X.Y.Z/` folder;
   - no absolute paths, no `..`, no links or devices;
   - at most 5,000 entries and 512 MiB unpacked.

   Extraction then uses Python's `data` filter as a second line of defence. The
   archive is extracted **from the same bytes that were hashed**, never re-read from
   disk. `VERSION` and the plugin manifest inside must both say `X.Y.Z`.
7. **Rollback point.** The installed program and the files the installer replaces
   are copied to `~/.local/share/sandevistan/rollback/<version>/` before anything
   changes. If that copy fails, nothing changes.
8. **Install.** The verified release's `install.sh --yes` runs from a private folder
   (`~/.cache/sandevistan/update`, mode 0700). It holds the mode-switch lock for the
   whole install, so no transition runs halfway through. Config writes from CONTROL
   DECK use their own lock, and the installer never rewrites an existing
   `config.toml`.
9. **Afterwards.** A fresh `sdvctl version --json` must report the new version for
   the program, the CLI, the plugin and the install record. The daemon must be
   running, and if CONTROL DECK was available before, it must be available again
   after the shell restart. **Any failure puts the saved version back**, user files
   included, since they were saved seconds earlier.

## Concurrency, interruption and local state

- **One at a time.** Updates and rollbacks share a non-blocking lock, so a second one
  is refused, not queued.
- **Interrupted updates.** `update.json` records the state and the process id. If the
  process is gone mid-install (power loss, logout), `sdvctl version`, `sdvctl update
  --status` and CONTROL DECK say "interrupted" and offer a retry or a rollback. A new
  rollback point is moved into place before the old one is deleted, so one always
  exists.
- **Rollback is explicit.** `sdvctl update --rollback` is the only way to an older
  version, and it asks first. It is recorded as a rollback you chose ("reverted"),
  not as a failed update, so CONTROL DECK and `sdvctl update --status` say *rolled
  back to X*. It restores the program and the files the installer
  replaces wholesale. It leaves `bindings.lua`, `hyprland.lua` and the menu file as
  they are now, because their marked blocks work with either version.
- **Local files are data.** `update.json` and the rollback point are yours and
  writable by you. They are read defensively:
  - unknown keys and wrong types are dropped, and text is made inert;
  - a release link that isn't this repository's is ignored;
  - a restore writes only to the fixed list of paths in the code, never to paths
    named in `snapshot.json`;
  - an incomplete rollback point is refused.
- **`SDV_UPDATE_FEED`** points the updater at a local folder instead of GitHub (for
  tests and staging). It changes where bytes come from, never what is accepted.
  Verification is identical. A test feeds it a well-formed release signed by another
  key, and it is refused.

## What it doesn't protect against

- **Anything already running as you.** Malware with your user's access can change
  `release-signers`, `sdvctl` or `~/.config` directly. The updater's checks protect
  the path from GitHub to your machine, not your account.
- **A compromised release key** (see below). The key is the single point of trust.
- **Being held back.** Someone who controls your network or GitHub's responses can hide
  a newer release from you (a "freeze"), or make a check fail. They can't make you
  install something unsigned or older. Release notes come from GitHub and aren't
  signed: read them as GitHub's text, which is why the plan shown comes from the
  verified installer itself.
- **Your first install.** `git clone` from GitHub trusts GitHub and TLS, as any first
  install from source does. To check a release by hand, see the last section.
- **Themes on rollback.** Bundled theme files are updated by the installer and not
  saved in the rollback point. Your own changes to them are never overwritten in
  either direction.

## Key rotation and compromise recovery

**Planned rotation** (a new key while the old one is still safe):
1. Add the new key to `share/release-signers` beside the old one, and release that
   version signed with the **old** key. Installed versions accept it, because they
   trust the old key, and from then on they trust both.
2. After enough time for people to update, remove the old key in a later release,
   signed with the new one.

**Lost key** (no signature can be made, but nothing is compromised): installed
versions can't accept a release signed only by a new key. Everyone updates once by
hand, exactly like the first upgrade from 0.1.x (README, Updating), to a release
whose `release-signers` lists the new key. Announce it in the release notes and
README. `sdvctl update` keeps refusing, safely, until then.

**Compromised key** (someone else may be able to sign):
1. Publish a security advisory (SECURITY.md) and pin a notice in the README.
2. Release a version that lists **only** a new key, signed with the new key. Installed
   versions will refuse it, which is intended: people install it by hand from the tag
   after checking the advisory, and that removes the compromised key.
3. Until they do, `sdvctl update` would accept releases signed with the compromised
   key. That window can't be closed remotely, because there is deliberately no online
   revocation service. The advisory says what to do: update by hand, or replace
   `~/.local/share/sandevistan/release-signers` with the new line.

## Checking a release by hand

```bash
v=0.2.0
base=https://github.com/laszlo-ratesic/omarchy-sandevistan/releases/download/v$v
curl -fLO "$base/sandevistan-$v.tar.gz" -fLO "$base/sandevistan-$v.SHA256SUMS" -fLO "$base/sandevistan-$v.SHA256SUMS.sig"
# The key line below is the one in share/release-signers; compare its fingerprint
# (ssh-keygen -lf) with the one in the README before you trust it.
grep '^sandevistan-release' share/release-signers >signers
ssh-keygen -Y verify -f signers -I sandevistan-release -n sandevistan-release \
  -s "sandevistan-$v.SHA256SUMS.sig" <"sandevistan-$v.SHA256SUMS"
sha256sum -c "sandevistan-$v.SHA256SUMS"
gh attestation verify "sandevistan-$v.tar.gz" --repo laszlo-ratesic/omarchy-sandevistan   # optional
tar xzf "sandevistan-$v.tar.gz" && cd "sandevistan-$v" && ./install.sh
```
