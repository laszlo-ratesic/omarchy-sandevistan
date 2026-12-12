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
- **YOU:** review the pull request.

## 2. Tests and CI

```bash
tests/run.sh                         # must exit 0: syntax, ShellCheck, privacy, unit tests, installer sandbox
tests/deck-focus-grab.sh             # in a Wayland session: CONTROL DECK stays open (exit 0)
```

CI must be green on the pull request, ShellCheck included. A skipped check is
reported as skipped, not passed.

## 3. Version and notes

- Put the same version in `VERSION` and in `plugin/manifest.json`'s `version` (see
  [Semantic Versioning](https://semver.org/)). `sdvctl` reads `VERSION` itself.
- In `CHANGELOG.md`, change *Unreleased* to `## [X.Y.Z] - YYYY-MM-DD` and add the
  link at the bottom.
- Write `docs/releases/vX.Y.Z.md`, the GitHub release notes, with:
  - what changed, for users;
  - how to update;
  - compatibility.
- Commit, re-run step 2, and get the pull request approved.
- **YOU:** merge the pull request.

## 4. Tag, build and attest

- **YOU:** tag the merged commit and push the tag:
  ```bash
  git switch main && git pull --ff-only
  git tag -a vX.Y.Z -m "SANDEVISTAN vX.Y.Z" && git push origin vX.Y.Z
  ```
- Then run the draft workflow (*Actions → release-draft → Run workflow*, tag
  `vX.Y.Z`), or `gh workflow run release-draft -f tag=vX.Y.Z`. It:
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

This downloads the signed draft and installs it with the real updater in the
installer sandbox (a throwaway HOME with stubbed session tools). The starting
install is this checkout labelled 0.0.1, holding the production `release-signers`.
It checks:
- the release is offered;
- it verifies against the production key;
- every piece reports X.Y.Z afterwards;
- the config and shortcuts are kept;
- rollback works.

Nothing is published, and the feed can't make the updater accept anything the
production key didn't sign. Optionally, also run the release candidate on the
reference laptop: `./install.sh` from the tag.

## 8. Publish: **YOU**

Read the draft on GitHub once more: notes, three assets, and no films on a patch
release. Then publish it (*Edit → Publish release*, or
`gh release edit vX.Y.Z --draft=false`). Publishing is the one step that reaches
every user's `sdvctl update`.

## 9. Smoke-test the published release

```bash
tools/stage-release.sh vX.Y.Z --live      # the published release, over HTTPS, as users get it
sdvctl update --check                     # on a machine running the previous version
```

On a machine with the previous version:
- `sdvctl update` installs the new one;
- `sdvctl version` agrees;
- CONTROL DECK → SYSTEM shows the new version.

## 10. Tell the people it affects

- Draft a reply for every issue the release fixes, with the update steps from the
  notes, and ask the reporter to confirm.
- **YOU:** approve and post the replies.
- Close an issue only when the reporter confirms, or after a reasonable wait with a
  note saying why.

## Who does what

| step | automated or scripted | needs **YOU** |
|---|---|---|
| 1. changes | branch, CHANGELOG | review |
| 2. tests | `tests/run.sh`, CI | |
| 3. version, notes | edits | merge |
| 4. build, attest | `release.yml` (draft only) | tag and push |
| 5. verify | `tools/verify-draft.sh` | |
| 6. sign | | `tools/sign-release.sh` (key + passphrase) |
| 7. stage | `tools/stage-release.sh` | |
| 8. publish | | publish the draft |
| 9. smoke test | `tools/stage-release.sh --live` | |
| 10. communicate | draft replies | post, close |

The 0.1.x releases came before this process. They are tags with notes, and are
installed from the tag with `install.sh`.
