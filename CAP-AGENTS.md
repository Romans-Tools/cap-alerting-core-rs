# CAP-AGENTS.md — Standing Instructions for AI Agents in This Repository

**Read this file first, before `CLAUDE.md`, `AGENTS.md`, or any source file.**

`AGENTS.md` (upstream-owned) accurately describes the Resgrid solution structure and is
useful reference. `CLAUDE.md` (upstream-owned) describes a dual-graph MCP tooling setup
that is **not present in this fork** — ignore its tool-usage instructions and explore
files normally. Everything in *this* file takes precedence over both.

---

## Project

This repository (`cap-alerting-core-rs`) is a private, lightly modified fork of
[Resgrid Core](https://github.com/Resgrid/Core), adapted as **RedCap** — a mission
alerting system for Civil Air Patrol. Its job is to activate members for missions over
email, SMS, and push notification. The CAD / dispatch-console feature set that Resgrid
is primarily built around is **not** part of RedCap's scope and is not being developed,
tested, or supported here. The fork tracks upstream via the `upstream` remote and
re-syncs on a roughly quarterly cadence, which is the single most important constraint
on how changes are made: every change must survive a merge from upstream with minimal
conflict, and must be obvious to a human reviewer resolving that merge.

---

## 1. Tier Policy

Prefer the lowest tier that can solve the problem. Escalating a tier requires a reason
stated in the PR description.

| Tier | What it is | Examples |
|---|---|---|
| **1 — Config** | Change values, not code. Environment variables, `Docker/` compose and env files, feature flags, `Resgrid.Config` values set at runtime. | Switching the SMS provider, capping container memory, pointing SMTP at a different host. |
| **2 — Sidecar** | New code in new files/projects that upstream does not own. Nothing upstream touches. | A standalone importer, a scheduled job in its own project, a helper script under `Tools/`. |
| **3 — Additive core** | New members added to upstream-owned files, without altering existing behavior. New method, new enum value, new optional parameter with a default. | Adding a CAP-specific notification method alongside the existing ones. |
| **PROHIBITED** | Structural changes to upstream code. | Renaming or deleting upstream types/methods/files, moving projects, reordering enum values, changing existing method signatures, reformatting files wholesale. |

Deleting upstream code, restructuring projects, and modifying authentication or identity
code are **out of scope for an agent acting on its own**. Stop and ask the operator.

## 2. Mark every upstream-file modification

Any edit to a file this fork did not create carries a marker comment at the point of
change, using the file's comment syntax:

```csharp
// CAP-MOD: <what changed> — <why>
```
```yaml
# CAP-MOD: <what changed> — <why>
```

The marker is what makes a quarterly upstream merge tractable: `git grep CAP-MOD` is the
complete list of this fork's divergence. A modification without a marker is a defect,
even if the change itself is correct.

Files created by this fork (`CAP-AGENTS.md`, `CONTRIBUTING.md`, `Docker/.env.example`,
`.github/CODEOWNERS`, anything else new) do not need per-line markers.

## 3. No secrets — ever

- No credential, token, API key, certificate, connection string with a password, or DSN
  containing a secret may be committed, and none may be pasted into an AI session.
- Every credential in a committed file is a `CHANGEME_*` placeholder or an empty value.
- Real values live only in gitignored files the operator fills in by hand
  (`Docker/.env`), or in the deployment platform's secret store.
- If you discover a real secret already committed — including one inherited from
  upstream — **stop and tell the operator**. Do not quietly rewrite history; a committed
  secret must be rotated, and that is the operator's call.

## 4. Small commits

One logical change per commit, with a message that says what changed and why. A commit
that touches governance files, compose configuration, and application code at once is
too big to review and too painful to resolve against an upstream merge.

## 5. Branching

Work on a task branch (`session-N/<short-name>`). Never commit directly to `master`.

---

## Security-sensitive paths

Changes under these paths require review from the professional-dev / security team
before merge. They are enforced by `.github/CODEOWNERS`; this list is the human-readable
version and the reason each path is on it.

| Path / pattern | Why |
|---|---|
| `Web/Resgrid.Web.Services/**` | The public REST API — the fork's main externally reachable attack surface. |
| `*Auth*`, `*Identity*`, `*Claims*` (any path) | Authentication, identity, and authorization. Out of scope for unattended agent work entirely. |
| `Providers/Resgrid.Providers.Number/**` | SMS/voice sending. A defect here pages real CAP members, or fails to when it matters. |
| `Providers/Resgrid.Providers.Email/**`, `Providers/Resgrid.Providers.Messaging/**` | The other two notification egress paths (email, push). Same blast radius. |
| `Repositories/**` | Data access — the place SQL injection and data-exposure defects live. |
| `**/*.csproj`, `nuget.config`, `Directory.Packages.props` | Dependency changes are supply-chain changes. |
| `Docker/**` | Deployment topology, credentials wiring, and exposed ports. |

## Out of scope without explicit operator sign-off

Branding/renaming, live SignalWire credentials or any real SMS send, droplet deployment,
TLS/nginx configuration, mobile apps, database schema changes, and upstream sync. If a
task appears to require one of these, stop and flag it rather than working around it.
