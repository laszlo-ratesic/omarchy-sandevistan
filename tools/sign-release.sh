#!/bin/bash
# Maintainer step between CI's draft release and publishing it by hand.
#
#   tools/sign-release.sh vX.Y.Z [SSH_KEY]     (default ~/.ssh/sandevistan-release)
#
# 1. rebuilds the archive from the tag locally and checks it is byte for byte
#    the one CI attached to the draft (and checks CI's build attestation);
# 2. signs the checksum file with the release key (ssh-keygen -Y sign) and
#    checks the signature against share/release-signers at that tag;
# 3. attaches the signature to the draft.
# It never publishes: review the draft on GitHub and publish it yourself.
# The private key stays on this machine; CI never sees it.
set -euo pipefail
die() { echo "sign-release: $*" >&2; exit 1; }
tag=${1:-}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || die "usage: tools/sign-release.sh vX.Y.Z [SSH_KEY]"
key=${2:-$HOME/.ssh/sandevistan-release}
v=${tag#v}; name=sandevistan-$v
cd "$(dirname "$0")/.."
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
[[ -f $key ]] || die "no signing key at $key"
[[ $(gh release view "$tag" --json isDraft -q .isDraft) == true ]] || die "$tag is not a draft release; refusing to change a published release"
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
tools/build-release.sh "$tag" "$w/local" >/dev/null
gh release download "$tag" -D "$w/ci" -p "$name.tar.gz" -p "$name.SHA256SUMS"
cmp -s "$w/local/$name.tar.gz" "$w/ci/$name.tar.gz" || die "CI's archive differs from a local build of $tag; don't sign it"
cmp -s "$w/local/$name.SHA256SUMS" "$w/ci/$name.SHA256SUMS" || die "CI's checksum file differs from the local one"
gh attestation verify "$w/ci/$name.tar.gz" --repo "$repo" >/dev/null || die "CI's build attestation doesn't verify"
echo "✓ CI's archive is a reproducible build of $tag, attested by the release workflow"
ssh-keygen -Y sign -q -f "$key" -n sandevistan-release "$w/local/$name.SHA256SUMS"
git show "$tag:share/release-signers" >"$w/signers"
ssh-keygen -Y verify -f "$w/signers" -I sandevistan-release -n sandevistan-release \
  -s "$w/local/$name.SHA256SUMS.sig" <"$w/local/$name.SHA256SUMS" >/dev/null ||
  die "the signature doesn't verify against share/release-signers at $tag"
echo "✓ signed; verifies against the keys $tag ships"
gh release upload "$tag" "$w/local/$name.SHA256SUMS.sig" --clobber
echo "✓ attached $name.SHA256SUMS.sig to the draft. Review it and publish by hand:"
gh release view "$tag" --json url -q .url
