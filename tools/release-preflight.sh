#!/bin/bash
# Before the tag (RELEASING.md step 4): is origin/main exactly the accepted
# candidate, green on that very commit, and ready to be vX.Y.Z? Reads only;
# prints the tag commands for the maintainer when every check passes.
#
#   tools/release-preflight.sh vX.Y.Z ACCEPTED_COMMIT
set -euo pipefail
REPO=laszlo-ratesic/omarchy-sandevistan
die() { echo "  ✕ $*" >&2; echo "NOT READY" >&2; exit 1; }
ok() { echo "  ✓ $*"; }
tag=${1:-} acc=${2:-}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ && -n $acc ]] || { echo "usage: tools/release-preflight.sh vX.Y.Z ACCEPTED_COMMIT" >&2; exit 2; }
v=${tag#v}
cd "$(dirname "$0")/.."
git fetch -q origin --tags
acc=$(git rev-parse -q --verify "$acc^{commit}") || die "no commit $2"
main=$(git rev-parse origin/main)
echo "preflight $tag: main $main, accepted $acc"

[[ $(git rev-parse "$main^{tree}") == "$(git rev-parse "$acc^{tree}")" ]] || die "main's files differ from the accepted commit: $(git diff --stat "$acc" "$main" | tail -1)"
ok "main has exactly the accepted commit's files"
git merge-base --is-ancestor "$acc" "$main" || die "the accepted commit is not in main's history"
ok "the accepted commit is in main's history"

runs=$(gh run list -R "$REPO" --commit "$main" --json name,status,conclusion)
[[ $(jq length <<<"$runs") -gt 0 ]] || die "no CI run for $main yet (wait for it)"
jq -e 'all(.status == "completed")' <<<"$runs" >/dev/null || die "CI on $main is still running"
jq -e 'all(.conclusion == "success")' <<<"$runs" >/dev/null || die "CI on $main: $(jq -r 'map("\(.name) \(.conclusion)") | join(", ")' <<<"$runs")"
ok "CI passed on $main itself ($(jq length <<<"$runs") run(s))"

[[ $(git show "$main:VERSION") == "$v" ]] || die "VERSION at main is $(git show "$main:VERSION"), not $v"
[[ $(git show "$main:plugin/manifest.json" | jq -r .version) == "$v" ]] || die "plugin/manifest.json version is not $v"
ok "VERSION and the plugin manifest say $v"
date=$(git show "$main:CHANGELOG.md" | sed -n "s/^## \[$v\] - \([0-9-]*\)$/\1/p")
[[ -n $date ]] || die "CHANGELOG.md has no '## [$v] - YYYY-MM-DD'"
grep -q "^\[$v\]: " < <(git show "$main:CHANGELOG.md") || die "CHANGELOG.md has no [$v] link"
if [[ $date == "$(date +%F)" ]]; then ok "CHANGELOG [$v] dated today ($date)"; else echo "  ▲ CHANGELOG [$v] is dated $date, today is $(date +%F): fix it if you publish today"; fi
git cat-file -e "$main:docs/releases/$tag.md" 2>/dev/null || die "no docs/releases/$tag.md at main"
ok "release notes docs/releases/$tag.md"

if git ls-remote --exit-code origin "refs/tags/$tag" >/dev/null; then die "$tag already exists on GitHub"; fi
ok "$tag is not taken"
prev=$(git describe --tags --abbrev=0 "$main" 2>/dev/null || true)
if [[ -n $prev ]] && grep -Eiq '\b(close[sd]?|fix(e[sd])?|resolve[sd]?):? #[0-9]+' < <(git log "$prev..$main" --format=%B); then
  echo "  ▲ a commit since $prev says 'fixes/closes/resolves #N': GitHub closed that issue when it reached main; reopen it if the reporter hasn't confirmed"
fi
echo "READY. The maintainer tags it:"
echo "  git tag -a $tag -m \"SANDEVISTAN $tag\" $main && git push origin refs/tags/$tag"
echo "then the draft is built from the tag itself:"
echo "  gh workflow run release-draft --ref $tag -f tag=$tag"
