#!/bin/bash
# Build a release's installable archive from its tag, reproducibly: the same
# tag gives the same bytes here and in CI (.github/workflows/release.yml), so
# the maintainer can rebuild before signing (tools/sign-release.sh).
#
#   tools/build-release.sh vX.Y.Z [OUTDIR]     (default OUTDIR: dist)
#
# Writes sandevistan-X.Y.Z.tar.gz and sandevistan-X.Y.Z.SHA256SUMS. Never
# includes the launch films or anything under tests/, tools/ or .github/.
set -euo pipefail
die() { echo "build-release: $*" >&2; exit 1; }
tag=${1:-}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || die "usage: tools/build-release.sh vX.Y.Z [OUTDIR]"
v=${tag#v}
out=${2:-dist}
cd "$(dirname "$0")/.."
git rev-parse -q --verify "refs/tags/$tag^{commit}" >/dev/null || die "no tag $tag"
[[ $(git show "$tag:VERSION") == "$v" ]] || die "VERSION at $tag is $(git show "$tag:VERSION"), not $v"
[[ $(git show "$tag:plugin/manifest.json" | jq -r .version) == "$v" ]] || die "plugin/manifest.json at $tag doesn't say $v"
grep -q "^## \[$v\]" < <(git show "$tag:CHANGELOG.md") || die "CHANGELOG.md at $tag has no [$v] section"
git cat-file -e "$tag:docs/releases/$tag.md" 2>/dev/null || die "no release notes docs/releases/$tag.md at $tag"
name=sandevistan-$v
mkdir -p "$out"
git -c tar.umask=0022 archive --format=tar --prefix="$name/" "$tag" | gzip -n -9 >"$out/$name.tar.gz"
listing=$(tar -tzf "$out/$name.tar.gz")
grep -qx "$name/install.sh" <<<"$listing" || die "archive has no install.sh"
if grep -E '(^|/)(tests|tools|\.github)/|SANDEVISTAN-launch|\.webp$' <<<"$listing"; then die "archive contains files it must not"; fi
size=$(stat -c %s "$out/$name.tar.gz")
((size < 128 * 1024 * 1024)) || die "archive is $size bytes; the updater accepts up to 128 MiB"
(cd "$out" && sha256sum "$name.tar.gz" >"$name.SHA256SUMS")
echo "$out/$name.tar.gz  $size bytes  $(cut -c1-16 "$out/$name.SHA256SUMS")…"
