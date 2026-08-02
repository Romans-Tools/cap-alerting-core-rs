# RedCap — Local Stack Bring-Up

How to bring the trimmed RedCap stack up on a workstation. Run every command from
the `Docker/` directory.

**Status:** these steps have **not yet been executed end-to-end.** The session that
wrote them had no Docker runtime available on the workstation. Treat the
troubleshooting section as predicted failure modes, not observed ones, and correct
this file as you go.

---

## What the stack contains

| Service | Image | Port(s) on host | mem_limit |
|---|---|---|---|
| web | resgridllc/resgridwebcore:0.6.70 | 5151 | 768m |
| api | resgridllc/resgridwebservices:0.6.70 | 5152 | 768m |
| events | resgridllc/resgridwebevents:0.6.70 | 5153 | 512m |
| worker | resgridllc/resgridworkersconsole:0.6.70 | — | 768m |
| db | SQL Server 2019 Express (built from `./db`) | 5157 → 1433 | 2560m |
| redis | redis:alpine | 5158 → 6379 | 256m |
| rabbitmq | rabbitmq:3 | 5159 → 5672 | 512m |
| mongodb | mongo:4.4.18 | 27017 | 512m |
| mailpit | axllent/mailpit | 8025 (UI) | 128m |
| nginx | nginx:1.15-alpine | 80, 443 | 128m |
| certbot | certbot/certbot | — | 128m |

Total of all limits: **~6.9 GB**. `mem_limit` is a ceiling, not a reservation —
actual usage will be lower, which is exactly what `RESOURCE-NOTES.md` is for.

Removed relative to upstream: the `elk` service (~2 GB) and the RabbitMQ
management UI. The `tracking` profile is not enabled. nginx and certbot are
defined but unconfigured — for local use, hit web/api directly on 5151/5152 over
plain HTTP. TLS is out of scope for session 1.

## Prerequisites

- Docker Desktop with the WSL2 backend (Windows) or Docker Engine (Linux).
- **At least 8 GB available to the Docker VM.** The limits above total ~6.9 GB;
  the default WSL2 allocation of 50% of host RAM may be under that. On Windows,
  create `%UserProfile%\.wslconfig`:
  ```ini
  [wsl2]
  memory=10GB
  processors=4
  ```
  then `wsl --shutdown` and restart Docker Desktop.
- Docker Compose v2 (`docker compose version` ≥ 2.x). The compose file uses YAML
  merge keys and `${VAR:?message}` interpolation, both v2 features.

## Step 1 — Generate the OIDC certificates

The api and events services need an encryption certificate and a signing
certificate, supplied as **base64 of a PFX with an empty password**. The loader is
`new X509Certificate2(Convert.FromBase64String(...))` with no password argument,
so a PFX protected by a password will throw at startup.

Both services must receive the **same** pair — events validates tokens issued by
api using the signing certificate.

> Upstream ships working private keys for these inline in `resgrid.env`. They are
> published in a public repository, so anyone can forge tokens with them. This
> fork removed them. Generate your own.

**Windows (PowerShell), no extra tooling required:**

```powershell
$enc = New-SelfSignedCertificate -Subject "CN=RedCap OIDC Encryption" `
  -KeyExportPolicy Exportable -KeyUsage KeyEncipherment,DataEncipherment `
  -NotAfter (Get-Date).AddYears(10) -CertStoreLocation Cert:\CurrentUser\My `
  -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider"
[Convert]::ToBase64String($enc.Export('Pfx'))   # -> OIDC_ENCRYPTION_CERT

$sig = New-SelfSignedCertificate -Subject "CN=RedCap OIDC Signing" `
  -KeyExportPolicy Exportable -KeyUsage DigitalSignature `
  -NotAfter (Get-Date).AddYears(10) -CertStoreLocation Cert:\CurrentUser\My `
  -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider"
[Convert]::ToBase64String($sig.Export('Pfx'))   # -> OIDC_SIGNING_CERT
```

`.Export('Pfx')` with no argument produces a password-less PFX, which is what the
loader expects. Paste each string into `.env` on a single line, unquoted.

**Linux / macOS (openssl):**

```bash
for kind in encryption signing; do
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$kind.key" -out "$kind.crt" -subj "/CN=RedCap OIDC ${kind}"
  openssl pkcs12 -export -out "$kind.pfx" -inkey "$kind.key" -in "$kind.crt" -passout pass:
  echo "$kind: $(base64 -w0 "$kind.pfx")"
done
```

Delete the intermediate `.key`/`.crt`/`.pfx` files afterward. They are gitignored,
but they are still private keys sitting on disk.

## Step 2 — Fill in `.env`

```bash
cp .env.example .env
```

Replace every `CHANGEME_*`. Leave the Sentry and SignalWire entries **blank** —
blank disables them cleanly, while a literal `CHANGEME_...` in a Sentry DSN throws
at logger initialization.

Generating values (any long random string works; the passphrases go through
PBKDF2, so length is not constrained):

```bash
openssl rand -base64 32 | tr -d '/+=$'
```

```powershell
# PowerShell equivalent
-join ((48..57) + (65..90) + (97..122) | Get-Random -Count 32 | % {[char]$_})
```

Two gotchas:

- A literal `$` in any value must be doubled to `$$`. Compose interpolates `.env`
  values, so `Pa$$w0rd` becomes `Pa`.
- The SQL Server `sa` password must satisfy SQL Server's own policy — 8+
  characters, at least three of uppercase / lowercase / digit / symbol — or the
  db container exits at startup.

`.env` is gitignored. Confirm before you ever commit:

```bash
git check-ignore -v .env      # must print a matching rule
```

## Step 3 — Validate before starting

```bash
docker compose config >/dev/null && echo OK
```

This fails loudly and names the variable if any required value is missing from
`.env`, which is the intended behavior — better than booting with an empty
password.

## Step 4 — Bring it up

```bash
docker compose up -d
docker compose logs -f worker
```

Expect a **slow first start**. The ordering is enforced by `WAIT_HOSTS`:
db, redis, rabbitmq, and mongo must accept connections before the app services
begin. On top of that:

- `db` sleeps 90s before creating the databases (`db/initdbs.sh`).
- `worker` waits an extra 90s (`WAIT_AFTER`) and, with `RESGRID__DODBUPGRADE=true`,
  runs the schema upgrade. It must finish before web/api are usable.
- `events` waits an extra 120s.

Five to ten minutes to a fully healthy stack on first run is normal. Watch the
worker log until the database upgrade completes.

## Step 5 — Verify

1. **Web UI** — http://localhost:5151. Complete setup; create a test department
   and admin user.
2. **API** — http://localhost:5152 responds.
3. **Mail** — trigger a test call/dispatch, then open Mailpit at
   http://localhost:8025. The message should appear there. Nothing is delivered
   to the outside world; Mailpit swallows everything.
4. **Memory** — record a snapshot and fill in `RESOURCE-NOTES.md`:
   ```bash
   docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}"
   ```
   Take it **after** the stack has been idle for a few minutes, then again under
   the dispatch test, and record both.
5. **`mem_limit` actually applied** — the `LIMIT` column of `docker stats` should
   show the configured cap, not total host RAM. If it shows host RAM, the limits
   are being ignored (see troubleshooting).

## Troubleshooting

**Every app service hangs, then dies at `WAIT_TIMEOUT`.**
Something in `WAIT_HOSTS` never opened. Check `docker compose ps` for a
dependency that is restarting. Note that upstream waited on RabbitMQ port
**15672** (the management UI); this fork uses `rabbitmq:3`, which has no
management plugin, so the wait targets moved to **5672**. If you ever restore
`rabbitmq:3-management`, both are valid — but do not reintroduce a wait on 15672
while running the plain image.

**`db` restarts in a loop.**
Almost always the `sa` password failing SQL Server's complexity policy. The error
is in `docker compose logs db`. Also check that
`Docker/docker-data/sql/{data,log,backup}` are writable — on Windows these are
bind mounts through the WSL2 filesystem, and a repo living on a mounted Windows
drive can hit permission and file-locking problems that SQL Server does not
tolerate. If so, move the checkout inside the WSL2 filesystem
(`\\wsl$\Ubuntu\home\...`) or convert those three bind mounts to named volumes.

**Databases never get created / login failures after changing a password.**
`db/initdbs.sh` reads `$SA_PASSWORD`. Mongo and RabbitMQ create their users on
the **first start of an empty data directory only** — changing
`MONGO_ROOT_*` or `RABBITMQ_*` in `.env` after the first bring-up has no effect.
Reset with `docker compose down -v` and clear `docker-data/mongo/`.

**No application logs anywhere.**
`ErrorLoggerType=1` (Sentry) with a blank DSN disables the Sentry SDK, and there
is no console sink in that path. Set
`RESGRID__SystemBehaviorConfig__ErrorLoggerType=2` in `resgrid.env` for console
logging while debugging, then set it back.

**`docker stats` shows the host's total RAM as the limit.**
`mem_limit` is honored by `docker compose` in non-swarm mode, which is how this
stack runs. If you deploy the same file with `docker stack deploy` (swarm),
`mem_limit` is ignored and you need `deploy.resources.limits.memory` instead.

**An app service is OOM-killed (exit code 137).**
Raise that service's `mem_limit` and record the new value with the reason in
`RESOURCE-NOTES.md` — that file is the input to the droplet sizing decision, so
a limit that had to be raised is exactly the data worth having.

## Teardown

```bash
docker compose down          # keep data
docker compose down -v       # also drop volumes; next start re-inits Mongo/Rabbit users
```

SQL Server data lives in bind mounts under `docker-data/sql/`, so `-v` does not
clear it. Delete those directories by hand for a truly clean slate.
