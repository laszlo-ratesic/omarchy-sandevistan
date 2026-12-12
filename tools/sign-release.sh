#!/bin/bash
# MAINTAINER ONLY, attended. Signs a verified draft's checksum file with the
# release key and attaches the signature to the draft. It never publishes.
#
#   tools/sign-release.sh vX.Y.Z [PATH_TO_PRIVATE_KEY]   (default ~/.ssh/sandevistan-release)
#
# The key is used only by ssh-keygen, which asks for its passphrase itself (or
# uses your ssh-agent). The passphrase is never an argument, an environment
# variable or a file, and this script never reads the key. Run it in your own
# terminal; don't hand it to CI or to an agent.
set -euo pipefail
die() { echo "sign-release: $*" >&2; exit 1; }
REPO=laszlo-ratesic/omarchy-sandevistan
tag=${1:-}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || die "usage: tools/sign-release.sh vX.Y.Z [KEY]"
key=${2:-$HOME/.ssh/sandevistan-release}
v=${tag#v}; name=sandevistan-$v
cd "$(dirname "$0")/.."
[[ -t 0 ]] || die "run this yourself, in a terminal"
[[ -f $key && -f $key.pub ]] || die "no key pair at $key"
tools/verify-draft.sh "$tag"                       # everything is re-checked first
w=$(mktemp -d)
trap '[[ -n $w && -d $w ]] && rm -rf -- "$w"' EXIT
tools/build-release.sh "$tag" "$w" >/dev/null       # the checksum file to sign, rebuilt here
git show "$tag:share/release-signers" >"$w/signers"
echo
echo "Signing $name.SHA256SUMS with $(ssh-keygen -lf "$key.pub" | cut -d' ' -f2)"
cat "$w/$name.SHA256SUMS"
read -r -p "Sign this release? [y/N] " ok
[[ $ok == [yY] ]] || die "not signed"
ssh-keygen -Y sign -f "$key" -n sandevistan-release "$w/$name.SHA256SUMS"
ssh-keygen -Y verify -f "$w/signers" -I sandevistan-release -n sandevistan-release \
  -s "$w/$name.SHA256SUMS.sig" <"$w/$name.SHA256SUMS" >/dev/null ||
  die "the signature doesn't verify against share/release-signers at $tag"
echo "✓ signed, and verifies against the keys $tag itself ships"
gh release upload "$tag" -R "$REPO" "$w/$name.SHA256SUMS.sig" --clobber
echo "✓ attached $name.SHA256SUMS.sig to the draft. Nothing is published."
echo "Next: tools/stage-release.sh $tag   (installs the signed draft in a sandbox)"
