# Exact synthetic candidate validation

The user requests direct main development. This optional pre-publication lane
uses one **manifest-only main push** to test an already reviewed, detached,
one-parent candidate from this same repository. It never creates a candidate
branch or PR, changes a feature file on main before verification, uses a
production backend or plugs in another identity. The infrastructure commit
introducing the lane is not evidence the hosted lane ran. The candidate exact
Git fetch from an unattached commit may be refused by GitHub. If so, stop and
mark validation unavailable. Do not substitute a branch, PR, archive,
different commit, changed runner pin or historical signed workflow.

## Before requesting a candidate check

Run the source guard regressions locally, without network:

```sh
python3 -B scripts/qa/test_candidate_validation.py
```

Freeze the current verified main commit B and an independently reviewed
candidate commit C with exactly one parent B. Record C's full commit and tree
SHA and exact sorted additions/modifications. Only ordinary API Java source
and tests, new migration SQL, OpenAPI and selected implementation documents
are eligible in the API lane; only Flutter Dart library and tests and selected
implementation documents are eligible in Flutter. The web lane allows ordinary
TypeScript/TSX source in `apps/web/app` and `apps/web/lib`, simple Next
`[parameter]` directories, collected top-level `test/*.test.ts` and
`e2e/**/*.spec.ts` or `.spec.tsx`, and the same selected documents. It does
not allow catch-all route segments, native fixtures, runner/config sources,
scripts, styles or dependency files. No dependency, build,
SDK/download, credential, runner, workflow, native packaging, historical
migration, file deletion, mode change, submodule or symlink may be included.
A later candidate needing one of these exclusions requires separate review.

Commit only `.github/qa/candidate-validation.json` to main as a new child M of B.
The manifest is read from the exact committed blob of M and must contain six
unique fields: `version` (integer 1), `lane` (api, flutter or web), `base` (B's
full 40 lowercase hex SHA), `candidate` (C's full SHA), `tree` (C's full tree
SHA), and `paths` (exact sorted unique changed relative paths). Put no values
other than these source identities in the manifest. No secrets, user records,
external URLs or generalized command arguments.

## Required evidence and publication

The workflow verifies the exact GitHub-hosted main-push identity, event
before/after identities (no force, creation, deletion or multi-commit push)
and manifest-only control commit. Each lane uses a separate clean checkout of C,
verifies actual detached SHA, tree, parent and exact changed files, with
credential persistence off. It fails closed if candidate retrieval or any
check is refused. Use only reviewed repository-owned source; arbitrary
candidate code still runs on a disposable hosted worker with its ordinary
dependency network access. There is no production data, secret input,
write-token permission, cache/artifact export or elevated external provider.
Existing synthetic Postgres credentials are local fixtures only.

An API pass proves only the ordinary PostgreSQL Maven verify suite using the
existing API lane's PostgreSQL 17.12, Java 21 and local-role/font preparation.
It does not run the additional specialized finance, case-lock or historical
guardian witness lanes. A Flutter pass proves only the existing native
packaging source check, pinned Flutter SDK checksum, locked dependencies,
analysis and host tests; not a signed app build or device. A web pass uses
the existing Clients lane's Node 24.22.3, locked npm install, TypeScript,
unit tests, optimized build, Chromium, unchanged guarded guardian transport
fixture and full ordinary browser suite. It is synthetic browser evidence,
not the separate signed live acceptance workflow or a live deployment.
Node dependency caching is disabled for this pre-publication lane. Record exact M, B,
C, C tree and run IDs, and the actual selected lane's successful checkouts,
guard and test result. A skipped lane, checkout failure, cancelled run or
ordinary M checks passing is not candidate evidence.

C and M are siblings: do not try to fast-forward from M directly to C.
After the correct exact candidate lane actually passes and M remains current,
create a new commit F with parent M and **exactly C's reviewed changed blobs**.
Verify that F's tree equals C's tree except for the manifest path, and that
F's diff against M has exactly C's reviewed paths and modes. Push only a
non-force expected-parent fast-forward of F. The ordinary main API,
Live acceptance and Clients workflows still run for F; candidate evidence
never replaces them or a release gate. Stop on concurrent main changes and
reconcile or obtain fresh exact candidate evidence; do not force a ref.
