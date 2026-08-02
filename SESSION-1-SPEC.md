# SESSION-1-SPEC — RedCap: Governance Files + Trimmed Local Stack

**Project context:** This repo (cap-alerting-core-rs) is a private, lightly modified
fork of Resgrid Core, being adapted as "RedCap" — a mission-alerting system for
Civil Air Patrol (email, SMS, push activation of members). We are NOT using the CAD
features. Upstream sync happens quarterly via the `upstream` remote, so all changes
must be minimal, additive, and marked. The upstream `AGENTS.md` describes the
solution structure; ignore the graph/MCP tooling instructions in `CLAUDE.md`
(that tooling is not present here) and explore files normally.

**Operator:** TPM driving this session. Work in small steps, explain what you're
changing before changing it, and stop and ask if anything requires deleting code,
restructuring projects, or touching authentication/identity code — those are out
of scope for this session.

---

## Governing rules (apply to this and every future session)

1. **Tier Policy:** config changes > sidecar tools > additive core changes.
   Structural changes to upstream code are prohibited.
2. Mark every modification to an upstream-owned file with a `# CAP-MOD:` or
   `// CAP-MOD:` comment explaining what changed and why.
3. **No secrets in the repo or in this session, ever.** All credentials are
   `CHANGEME` placeholders. Real values live only in gitignored files the
   operator fills in by hand.
4. Small commits with clear messages, one logical change each.
5. Work on a branch: `session-1/trimmed-stack`. Do not commit to master.

---

## Task 1 — Governance files (commit these first)

Create in repo root:

- **`CAP-AGENTS.md`** — standing instructions for AI agents in this repo:
  the Tier Policy, CAP-MOD marking rule, secrets rule, the security-sensitive
  path list (below), and a one-paragraph project description. Future sessions
  read this file first.
- **`CODEOWNERS`** (in `.github/`) — require review from the professional-dev
  team (placeholder team name `@Romans-Tools/security-reviewers`, operator will
  adjust) on: `Web/Resgrid.Web.Services/**` (API), anything matching
  `*Auth*`/`*Identity*`/`*Claims*`, `Providers/Resgrid.Providers.Number/**` and
  other notification-sending providers, `Repositories/**`, all `*.csproj` and
  `nuget.config` (dependency changes), and `Docker/**`.
- **`CONTRIBUTING.md`** — brief: the Tier Policy, the pipeline
  (spec → AI implementation → CI → TPM review → security gate → deploy),
  merges-only/no-rebase rule on master, upstream sync procedure.

## Task 2 — Trimmed Docker stack

Work in `Docker/`. Modify `docker-compose.yml` and `resgrid.env`:

1. **Remove the `elk` service** entirely. Set error logging to Sentry
   (`RESGRID__SystemBehaviorConfig__ErrorLoggerType=1`) and add a placeholder
   Sentry DSN env entry (find the exact config key by inspecting
   `Core/Resgrid.Config` — likely an ExternalErrorConfig setting).
2. **RabbitMQ:** switch image `rabbitmq:3-management` → `rabbitmq:3`.
3. **Memory caps:** add `mem_limit` to every service. Starting values:
   db 2560m (plus `MSSQL_MEMORY_LIMIT_MB=2048` env), mongodb 512m,
   rabbitmq 512m, redis 256m, web/api/worker 768m each, events 512m,
   nginx/certbot 128m. Note: compose spec v3.9 + docker compose (non-swarm)
   honors `mem_limit`; verify it applies with `docker stats` after bring-up.
4. **Credentials → placeholders:** replace every hardcoded password/secret in
   compose and `resgrid.env` (SQL SA password, RabbitMQ user/pass, Mongo
   root user/pass, passphrases, cert values) with `CHANGEME_*` placeholders
   wired through env variables.
5. **Env pattern:** produce `Docker/.env.example` (all placeholders, committed)
   and ensure `Docker/.env` and any file containing real values is in
   `.gitignore`. Compose reads from `.env`.
6. **SMS/email config:** set SMS provider to SignalWire primary
   (`SmsProviderType` — confirm the env key against
   `Core/Resgrid.Config/NumberProviderConfig.cs` and `SystemBehaviorConfig.cs`),
   placeholders for SignalWire credentials; email stays SMTP
   (`OutboundEmailType=1`).
7. **Local mail catcher:** add a `mailpit` service (image `axllent/mailpit`,
   mem_limit 128m) and point the SMTP config at it for local testing
   (host `mailpit`, port 1025; UI on 8025).
8. Do NOT enable the `tracking` profile. Do not remove mongodb, redis, or
   rabbitmq — they are hard dependencies.
9. Leave nginx/certbot defined but it's acceptable for local bring-up to hit
   the web/api ports directly (5151/5152) without TLS.

## Task 3 — Local bring-up and verification

1. Copy `.env.example` → `.env`; operator fills real-enough local values
   (local passwords can be generated throwaways — still not committed).
2. `docker compose up -d` from `Docker/`. Watch logs; the WAIT_HOSTS gating
   means db/redis/rabbitmq/mongo must come healthy before app services start.
   Debug and fix bring-up failures iteratively (image availability, volume
   paths on Windows/WSL2, wait timeouts).
3. Record actual memory usage per container (`docker stats --no-stream`)
   in a `Docker/RESOURCE-NOTES.md` — this data drives the droplet sizing
   decision.

## Acceptance criteria (all must pass)

- [ ] Governance files committed on the branch.
- [ ] `docker compose config` validates; stack comes up with ELK absent.
- [ ] Web UI loads on http://localhost:5151; setup completes; a test
      department and admin user exist.
- [ ] A test call/dispatch generates an email visible in Mailpit's UI
      (http://localhost:8025).
- [ ] No real secret appears in any committed file (`git log -p` spot-check
      + gitleaks if available).
- [ ] `RESOURCE-NOTES.md` contains per-container memory snapshot.
- [ ] Every modified upstream file carries a CAP-MOD comment.

## Explicitly OUT of scope for session 1

Branding/renaming, SignalWire live credentials or any real SMS send, droplet
deployment, TLS/nginx configuration, mobile apps, database changes, upstream
sync. If a task above seems to require any of these, stop and flag it.
