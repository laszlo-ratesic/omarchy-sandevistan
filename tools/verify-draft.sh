#!/bin/bash
# Check a draft release before anyone signs it. Needs no key; safe to run by
# anyone with read access (gh auth). Refuses unless ALL of these hold:
#   - vX.Y.Z is a DRAFT release of laszlo-ratesic/omarchy-sandevistan;
#   - the tag on GitHub points at the same commit as the local tag;
#   - the attached archive is byte for byte a local rebuild of that tag
#     (tools/build-release.sh), and the checksum file matches;
#   - its build-provenance attestation verifies, and was made by this repo's
#     release workflow, from refs/tags/vX.Y.Z at that commit, on a
#     GitHub-hosted runner.
#
#   tools/verify-draft.sh vX.Y.Z
set -euo pipefail
die() { echo "verify-draft: $*" >&2; exit 1; }
REPO=laszlo-ratesic/omarchy-sandevistan
tag=${1:-}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || die "usage: tools/verify-draft.sh vX.Y.Z"
v=${tag#v}; name=sandevistan-$v
cd "$(dirname "$0")/.."
[[ $(gh release view "$tag" -R "$REPO" --json isDraft -q .isDraft) == true ]] || die "$tag is not a draft release of $REPO"
commit=$(git rev-parse "refs/tags/$tag^{commit}") || die "no local tag $tag (git fetch --tags)"
remote=$(git ls-remote "https://github.com/$REPO.git" "refs/tags/$tag^{}" "refs/tags/$tag" | awk '{print $1}' | tail -1)
[[ $remote == "$commit" ]] || die "tag $tag on GitHub ($remote) is not the local $tag ($commit)"
w=$(mktemp -d)
trap '[[ -n $w && -d $w ]] && rm -rf -- "$w"' EXIT
tools/build-release.sh "$tag" "$w/local" >/dev/null
gh release download "$tag" -R "$REPO" -D "$w/draft" -p "$name.tar.gz" -p "$name.SHA256SUMS"
cmp -s "$w/local/$name.tar.gz" "$w/draft/$name.tar.gz" || die "the draft's archive is not a reproducible build of $tag"
cmp -s "$w/local/$name.SHA256SUMS" "$w/draft/$name.SHA256SUMS" || die "the draft's checksum file differs from a local build"
gh attestation verify "$w/draft/$name.tar.gz" --repo "$REPO" \
  --signer-workflow "$REPO/.github/workflows/release.yml" \
  --source-ref "refs/tags/$tag" --source-digest "$commit" \
  --deny-self-hosted-runners >/dev/null || die "build provenance does not verify for $REPO@$tag ($commit)"
echo "✓ $tag is a draft of $REPO"
echo "✓ tag → $commit (same on GitHub and here)"
echo "✓ $name.tar.gz is a byte-for-byte rebuild of the tag: sha256 $(cut -c1-64 "$w/local/$name.SHA256SUMS")"
echo "✓ provenance: built by .github/workflows/release.yml from refs/tags/$tag on a GitHub-hosted runner"
echo
echo "Ready for the maintainer to sign:  tools/sign-release.sh $tag"
