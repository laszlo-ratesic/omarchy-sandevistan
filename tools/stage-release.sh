#!/bin/bash
# Production validation without publishing: installs a SIGNED DRAFT with the
# real updater, in tests/install-sandbox.sh's throwaway HOME (stubbed session
# tools: the running desktop, shell and install are never touched).
#
#   tools/stage-release.sh vX.Y.Z           the draft, from GitHub (gh auth)
#   tools/stage-release.sh vX.Y.Z --live    the PUBLISHED release, over HTTPS
#                                           exactly as users get it (smoke test)
#
# Then, in a Wayland session, the same release through CONTROL DECK's Install
# (tests/deck-update-handoff.sh: nested compositor, the real deck, the shell
# restart and reopen, rollback). Without a session that part is reported as
# skipped, not passed.
#
# The draft's real assets go into a local feed (SDV_UPDATE_FEED). The feed only
# changes where bytes come from: they must still verify against the
# release-signers shipped in this checkout, i.e. the production key. Nothing
# in the feed or this script can make the updater accept an unsigned or
# differently signed archive, and nothing is published.
set -euo pipefail
die() { echo "stage-release: $*" >&2; exit 1; }
REPO=laszlo-ratesic/omarchy-sandevistan
tag=${1:-}; mode=${2:-draft}
[[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || die "usage: tools/stage-release.sh vX.Y.Z [--live]"
v=${tag#v}; name=sandevistan-$v
cd "$(dirname "$0")/.."
w=$(mktemp -d)
trap '[[ -n $w && -d $w ]] && rm -rf -- "$w"' EXIT
deck() { # deck FEED: the release through CONTROL DECK, if there is a session to nest in
  if [[ -n ${WAYLAND_DISPLAY:-} ]] && command -v Hyprland >/dev/null; then
    tests/deck-update-handoff.sh "$1" "$v"
  else
    echo "CONTROL DECK handoff: SKIPPED (needs a Wayland session with Hyprland)"
  fi
}
# (defined before --live, which calls it: v0.2.0 shipped this after the call)
if [[ $mode == --live ]]; then
  [[ $(gh release view "$tag" -R "$REPO" --json isDraft -q .isDraft) == false ]] || die "$tag is not published"
  SDV_STAGE=github SDV_STAGE_VERSION=$v tests/install-sandbox.sh --stage-only
  deck github
  exit
fi
[[ $(gh release view "$tag" -R "$REPO" --json isDraft -q .isDraft) == true ]] || die "$tag is not a draft"
mkdir "$w/feed"
gh release download "$tag" -R "$REPO" -D "$w/feed" -p "$name.tar.gz" -p "$name.SHA256SUMS" -p "$name.SHA256SUMS.sig" ||
  die "the draft is missing an asset (signed yet? tools/sign-release.sh $tag)"
# The draft's metadata, in the shape GitHub's API gives a published release.
jq -n --arg t "$tag" --arg base "https://github.com/$REPO/releases" --argjson a "$(stat -c %s "$w/feed/$name.tar.gz")" \
  --argjson s "$(stat -c %s "$w/feed/$name.SHA256SUMS")" --argjson g "$(stat -c %s "$w/feed/$name.SHA256SUMS.sig")" \
  --arg n "$name" --rawfile body <(gh release view "$tag" -R "$REPO" --json body -q .body) '
  [{tag_name: $t, draft: false, prerelease: false, body: $body, html_url: "\($base)/tag/\($t)", published_at: "staged",
    assets: [{name: "\($n).tar.gz", size: $a, browser_download_url: "\($base)/download/\($t)/\($n).tar.gz"},
             {name: "\($n).SHA256SUMS", size: $s, browser_download_url: "\($base)/download/\($t)/\($n).SHA256SUMS"},
             {name: "\($n).SHA256SUMS.sig", size: $g, browser_download_url: "\($base)/download/\($t)/\($n).SHA256SUMS.sig"}]}]' \
  >"$w/feed/releases.json"
SDV_STAGE=$w/feed SDV_STAGE_VERSION=$v tests/install-sandbox.sh --stage-only
deck "$w/feed"
