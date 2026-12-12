# Releasing

The ordinary way a SANDEVISTAN release is made. Steps marked **YOU** are the
maintainer's own and are never automated or delegated: approving, tagging,
signing, publishing and talking to users. Everything else is scripted and can be
run by anyone, including a coding agent, with read access and `gh` signed in.
The rules in [AGENTS.md](AGENTS.md) apply throughout: a red test stops the release.

The trust model this protects is in [docs/UPDATING.md](docs/UPDATING.md).

## 1. Prepare and review the changes

- Do the work on a branch, and open a pull request against `main`.
- Each change gets a CHANGELOG line under *Unreleased*.
- Refer to issues as `Refs #N`, never `Fixes #N`, `Closes #N` or `Resolves #N`,
  in commits, pull requests and merge messages. GitHub closes the issue when such a
  message reaches `main`. An issue stays open until its reporter confirms the fix
  (step 10). That's how #1 was closed by mistake at the 0.1.1 merge.
- **YOU:** review the pull request.

## 2. Tests and CI

```bash
tests/run.sh                         # must exit 0: syntax, ShellCheck, privacy, unit tests, installer sandbox
tests/deck-focus-grab.sh             # in a Wayland session: CONTROL DECK stays open (exit 0)
tests/deck-update-handoff.sh         # in a Wayland session: the deck's Install, restart, reopen, rollback (exit 0)
```

CI must be green on the pull request, ShellCheck included. A skipped check is
reported as skipped, not passed.

## 3. Version, notes and acceptance

- Put the same version in `VERSION` and in `plugin/manifest.json`'s `version` (see
  [Semantic Versioning](https://semver.org/)). `sdvctl` reads `VERSION` itself.
- In `CHANGELOG.md`, change *Unreleased* to `## [X.Y.Z] - YYYY-MM-DD` and add the
  link at the bottom.
- Write `docs/releases/vX.Y.Z.md`, the GitHub release notes, with:
  - what changed, for users;
  - how to update;
  - compatibility.
- Commit, push, and wait for CI on that commit: this is the **release candidate**.
- **YOU: acceptance, on the exact candidate.** On the reference laptop, from a
  clone at the candidate commit:
  ```bash
  git rev-parse HEAD && ./install.sh
  tools/check-install.sh HEAD          # must say "0 differ": you are testing this commit
  ```
  Then run the manual checklist in [docs/TESTING.md](docs/TESTING.md), and record
  "accepted at `<full SHA>`" in the pull request. Any later change to behaviour
  (code, QML, installer, config) means a new candidate and a new acceptance;
  documentation-only changes don't, but say so in the pull request.

## 4. Merge, tag, build and attest

- **YOU** approve the merge. It is a merge commit, and it only goes through if the
  pull request still ends at the accepted commit:
  ```bash
  gh pr merge N --merge --match-head-commit <accepted SHA> \
    --subject "Merge #N: vX.Y.Z, <summary>" --body "Accepted at <accepted SHA>. Refs #<issue>"
  ```
  `main` requires an approving review. The maintainer merges their own pull
  requests through the ruleset's *Repository admin, pull requests only* bypass, so
  force pushes and deletions of `main` stay blocked for everyone.
- Wait for CI on the merge commit itself, then:
  ```bash
  tools/release-preflight.sh vX.Y.Z <accepted SHA>
  ```
  It refuses unless all of these hold:
  - `main`'s files are exactly the accepted commit's;
  - CI passed on `main`'s own commit;
  - VERSION, manifest, CHANGELOG (with its date) and notes say X.Y.Z;
  - the tag is free.

  It also warns about issue-closing words. When it says READY, it prints the tag
  command.
- **YOU:** tag that commit and push the tag (the command preflight printed).
- Then run the draft workflow **from the tag**:
  ```bash
  gh workflow run release-draft --ref vX.Y.Z -f tag=vX.Y.Z
  ```
  In the browser: *Actions → release-draft → Run workflow*, choose the tag
  `vX.Y.Z` under *Use workflow from*, and enter it again as the input. Started from
  a branch, the provenance would name the branch and the draft couldn't be signed.
  The workflow now refuses that before building anything; v0.2.0's first draft
  was built that way and had to be deleted and rebuilt. The workflow:
  1. tests the tag;
  2. builds `sandevistan-X.Y.Z.tar.gz` with `tools/build-release.sh`;
  3. records a build-provenance attestation;
  4. creates a **draft** release with the archive and checksum.

  It can't publish, and it never sees the signing key.

## 5. Verify the draft

```bash
git fetch --tags
tools/verify-draft.sh vX.Y.Z
```

It refuses unless all of these hold:
- the release is a draft of this repository;
- the tag on GitHub is the local tag;
- the archive is a byte-for-byte rebuild of that tag;
- the provenance says it was built by `release.yml` from `refs/tags/vX.Y.Z` at that
  commit, on a GitHub-hosted runner.

## 6. Sign: **YOU**

In your own terminal, never in CI and never through an agent:

```bash
tools/sign-release.sh vX.Y.Z          # uses ~/.ssh/sandevistan-release
```

It first re-runs step 5, then shows the checksum line and asks. `ssh-keygen` asks for
the key's passphrase itself (or uses your ssh-agent). The passphrase is never an
argument, an environment variable or a file, and the script never reads the key.
It attaches `sandevistan-X.Y.Z.SHA256SUMS.sig` to the draft.

## 7. Verify the signature, and stage the release

```bash
tools/stage-release.sh vX.Y.Z
```

This downloads the signed draft and installs it twice, from a starting install
that is this checkout labelled 0.0.1, holding the production `release-signers`:

1. **From the command line**, with the real updater in the installer sandbox (a
   throwaway HOME with stubbed session tools). It checks:
   - the release is offered;
   - it verifies against the production key;
   - every piece reports X.Y.Z afterwards;
   - the config and shortcuts are kept;
   - rollback works.
2. **From CONTROL DECK** (`tests/deck-update-handoff.sh`, in a Wayland session). The
   installed deck runs in a nested compositor, then:
   - Check for updates, then Install;
   - the detached update and the shell restart (only the nested shell's);
   - the deck reopening on SYSTEM with the verified result;
   - `sdvctl update --rollback`, and the deck showing it.

   Without a session, this part is reported as SKIPPED.

Nothing is published, and the feed can't make the updater accept anything the
production key didn't sign. Optionally, also run the release candidate on the
reference laptop: `./install.sh` from the tag.

## 8. Publish: **YOU**

Read the draft on GitHub once more: the notes (the same text as
`docs/releases/vX.Y.Z.md` at the tag), three assets, and no films on a patch
release. Then publish it (*Edit → Publish release*, or
`gh release edit vX.Y.Z --draft=false --latest`). Publishing is the one step that
reaches every user's `sdvctl update`. Older releases and tags are never edited.

## 9. Smoke-test the published release

```bash
tools/stage-release.sh vX.Y.Z --live      # the published release, over HTTPS, as users get it
sdvctl update --check                     # on a machine running the previous version
```

On a machine with the previous version:
- `sdvctl update` installs the new one;
- `sdvctl version` agrees;
- CONTROL DECK → SYSTEM shows the new version.

Also check:
- **The README procedures:** both update procedures in the release notes, run
  against GitHub (a clone kept from the previous tag and a fresh
  `git clone --branch vX.Y.Z --depth 1`), end on the tagged commit.
- **The website:** update the project dossier on airevening.dev (version, release
  link, install and update commands).
- **Consistency:** GitHub release, README, CHANGELOG, release notes, the website
  and `sdvctl version` all say X.Y.Z.

## 10. Tell the people it affects

- Draft a reply for every issue the release fixes, with the update steps from the
  notes, and ask the reporter to confirm. Check that none of them was closed by the
  merge; reopen any that was.
- **YOU:** approve and post the replies.
- Close an issue only when the reporter confirms, or after a reasonable wait with a
  note saying why.

## Who does what

| step | automated or scripted | needs **YOU** |
|---|---|---|
| 1. changes | branch, CHANGELOG | review |
| 2. tests | `tests/run.sh`, runtime tests, CI | |
| 3. version, notes, acceptance | edits, `tools/check-install.sh` | acceptance on the exact SHA |
| 4. merge, tag, build, attest | `tools/release-preflight.sh`, `release.yml` (draft only) | merge, tag and push |
| 5. verify | `tools/verify-draft.sh` | |
| 6. sign | | `tools/sign-release.sh` (key + passphrase) |
| 7. stage | `tools/stage-release.sh` | |
| 8. publish | | publish the draft |
| 9. smoke test | `tools/stage-release.sh --live`, README procedures, website | |
| 10. communicate | draft replies | post, close |

The 0.1.x releases have no signed assets: they are tags with notes, installed from
the tag with `install.sh`. 0.1.1 already followed steps 1–4 and 8–10.

## Hardening, not yet done

- **Pin GitHub Actions by commit SHA.** `actions/checkout@v4` and
  `actions/attest-build-provenance@v2` (ci.yml, release.yml) follow movable tags.
  `tools/verify-draft.sh` rebuilds the archive locally and refuses a draft that
  differs, so a tampered action can't change what gets signed. But it runs with
  the workflow's token and signs the provenance, so pin each action to a full
  commit SHA with the version as a comment, and update the pins deliberately.
  Recorded after v0.2.0.
