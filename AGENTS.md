# Engineering rules for people and coding agents

SANDEVISTAN runs inside people's desktop sessions. These rules sit on top of
[CONTRIBUTING.md](CONTRIBUTING.md) and are not optional. Each one exists because
breaking it has already caused, or nearly caused, a real problem.

## Deleting things

- **Never delete with a wildcard on a path built from a variable**
  (`rm -f "$dir"/*`, `rm -rf "$out/$name"-*`). If the variable is ever empty
  or wrong, the wildcard reaches somewhere else.
- **Prefer a new temporary directory to clearing an old one.** Allocate with
  `mktemp -d` (or `tempfile.mkdtemp`), use it, and remove that one directory on exit.
- **Check the target before any destructive operation.** The path must be
  non-empty, absolute, and inside the directory you created or the one the tool
  owns (`${DATA:?}`, `[[ $p == "$T"/* ]]`). Delete named files rather than patterns.
- **Keep cleanup narrow.** Remove only what this run created.
- **Never run broad destructive operations against the host**: no clearing of
  `~/.config`, `~/.cache`, `/tmp` or the session; no killing of user processes. Tests
  run in throwaway `$HOME`s with stubbed session tools (`tests/install-sandbox.sh`).

## Test results

- **A test's result is the test runner's exit status, never that of a command
  its output was piped into.** `python3 -m unittest … | tail -3` exits with `tail`'s
  status. Use `set -o pipefail`, `${PIPESTATUS[0]}`, or write the output to a file and
  check the runner's own status.
- **Don't chain later steps on a filtered pipeline.** `tests && git commit` is only
  meaningful if `tests` is the test runner itself.
- **Gate commits and pushes on the tests that cover the change**, with `if` or `&&`,
  never `;`. A change to a runtime test is not verified until that test has run and
  passed.
- **Tests must not leak environment changes.** A test that changes `os.environ`,
  the working directory or a module's globals restores them (`mock.patch.dict`,
  `tearDownModule`). A test that needs system tools sets its own `PATH` rather than
  inheriting whatever the previous module left behind.
- **Failed tests block release preparation.** No version bump, tag, draft or release
  note goes ahead while `tests/run.sh` or CI is red, and a skipped check is reported
  as skipped, not as passed.
- **Mocked tests prove code paths, not production behaviour.** Say which one a
  result is.

## Releases and trust

Why these exist: on 2026-12-09 the maintainer accepted the CONTROL DECK on the
working tree as it stood at 16:23. A commit four minutes later changed the deck's
keyboard focus, and v0.1.0 shipped with that change and without a new acceptance
test. The deck closed itself on open for every user (#1). The acceptance test was
valid; it just wasn't tied to what shipped.

- **Human acceptance names an exact commit SHA.** Record it in the pull request
  ("accepted at `abc1234`, checklist in docs/TESTING.md"). A test of "the branch"
  or "my install" doesn't count unless the installed files are shown to match that
  commit.
- **A later change to accepted behaviour needs a new acceptance test.** Code,
  QML, installer and config changes count; documentation, tests and CI changes
  don't, but say so in the pull request.
- **The release is built from the accepted, approved commit**, and that is
  checked: the merged `main` tree equals the candidate's tree, and the tag points at
  it. Release archives are rebuilt and compared byte for byte (RELEASING.md).
- **CI passes on the final release candidate itself**, the exact commit that is
  tagged, not an earlier push.
- **Tests covering a change pass before it is committed or pushed** (above).
- **Release preparation never trusts a pipeline's exit status** (above): each
  verification step checks its own tool's status.
- **Issues are referenced, never closed by keyword.** Write `Refs #N`. `Fixes #N`,
  `Closes #N` and `Resolves #N` in a commit, pull request or merge message close the
  issue when it reaches `main`, before the reporter has confirmed anything. That's
  how #1 was closed at the 0.1.1 merge.

- **Nothing is published, tagged, merged or posted without the maintainer's
  explicit approval** (see [RELEASING.md](RELEASING.md) and docs/TESTING.md).
- **Never read, copy or handle a private signing key or its passphrase.** Signing
  is done by the maintainer, interactively, on their own machine.
