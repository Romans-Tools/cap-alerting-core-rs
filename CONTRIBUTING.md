# Contributing to RedCap (cap-alerting-core-rs)

This is a **private fork** of [Resgrid Core](https://github.com/Resgrid/Core), adapted as
RedCap — a mission alerting system for Civil Air Patrol. This document governs work in
*this* repository. The upstream project's contributor guide lives at
[`.github/CONTRIBUTING.md`](.github/CONTRIBUTING.md) and applies only if you are
submitting a patch back to Resgrid.

AI agents: read [`CAP-AGENTS.md`](CAP-AGENTS.md) first — it is the authoritative version
of the rules summarized here.

---

## Tier Policy

The fork re-syncs from upstream quarterly. Every change must survive that merge. Prefer
the lowest tier that solves the problem, and state your reason in the PR if you escalate.

1. **Config** — change values, not code (`Docker/` env and compose files, `Resgrid.Config`
   values supplied at runtime, feature flags).
2. **Sidecar** — new code in new files or projects that upstream does not own.
3. **Additive core** — new members added to upstream-owned files, leaving existing
   behavior untouched.

**Prohibited:** structural changes to upstream code — renaming or deleting upstream
types, methods, or files; moving projects; reordering enum values; changing existing
method signatures; wholesale reformatting.

Every modification to an upstream-owned file must carry a marker comment at the point of
change:

```
// CAP-MOD: <what changed> — <why>
```

`git grep CAP-MOD` is the complete inventory of this fork's divergence from upstream. An
unmarked modification is a defect even when the change itself is correct.

## Secrets

No credential, key, certificate, or secret-bearing connection string is ever committed,
and none is ever pasted into an AI session. Committed files contain `CHANGEME_*`
placeholders or empty values only. Real values live in `Docker/.env` (gitignored) or in
the deployment platform's secret store.

If you find a real secret in the repository — including one inherited from upstream —
stop and raise it with the TPM. It needs rotating, not just deleting.

## Pipeline

Every change moves through these stages in order:

1. **Spec** — the TPM writes a session spec describing the intended change, its scope,
   and what is explicitly out of scope.
2. **AI implementation** — an agent implements the spec on a task branch
   (`session-N/<short-name>`), in small commits, one logical change each.
3. **CI** — build and tests must be green (`.github/workflows/dotnet.yml`).
4. **TPM review** — scope, correctness, and CAP-MOD markers.
5. **Security gate** — required review from the owners listed in
   [`.github/CODEOWNERS`](.github/CODEOWNERS) for any change touching a
   security-sensitive path (API surface, auth/identity, notification providers,
   repositories, dependencies, `Docker/`).
6. **Deploy.**

## Branching and merge rules on `master`

- Never commit directly to `master`. Work on `session-N/<short-name>` task branches.
- **Merge commits only on `master` — no rebase, no squash-rebase, no force-push.** The
  merge history is what makes a quarterly upstream merge resolvable; rewriting it
  destroys the record of which side a given line came from. Squash merges are
  particularly damaging here because they collapse a branch into a single commit with no
  ancestry link to upstream.
- Delete task branches after merge.

## Upstream sync procedure

Run roughly quarterly, by the TPM, never unattended by an agent.

1. Confirm `master` is clean and CI is green.
2. Fetch upstream:
   ```
   git remote add upstream https://github.com/Resgrid/Core.git   # first time only
   git fetch upstream
   ```
3. Branch the sync: `git checkout -b sync/upstream-YYYY-QN master`.
4. Take inventory of local divergence before merging — `git grep -n CAP-MOD` — and keep
   that list open while resolving conflicts.
5. `git merge upstream/master` (a **merge**, never a rebase).
6. Resolve conflicts. In an upstream-owned file, the default resolution is *take
   upstream's version and re-apply the CAP-MOD change on top of it*, keeping the marker
   comment. If a CAP-MOD no longer applies because upstream changed the surrounding code,
   delete it and note the removal in the PR.
7. Verify every marker survived: the `git grep -n CAP-MOD` inventory after the merge
   should match the one from step 4, minus any deliberate removals.
8. Local bring-up per [`Docker/README-BRINGUP.md`](Docker/README-BRINGUP.md), then CI,
   then TPM review, then merge to `master` as a merge commit.

## Commits

One logical change per commit. Write the message so a reviewer resolving next quarter's
upstream merge understands *why* the change exists, not just what it did.
