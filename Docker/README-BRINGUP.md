# RedCap — Stack Bring-Up

How to bring the trimmed RedCap stack up on a deployed Linux host. Run every
command from the `Docker/` directory of the checkout on that host.

There is no local/workstation bring-up path — RedCap is only ever run in a
deployed environment.

**Status: these steps have NOT been executed end-to-end.** They were written
without access to a Docker runtime. Treat the troubleshooting section as
predicted failure modes, not observed ones, and correct this file as you go. The
first person to run this should expect to fix things in it.

> **Deploying the droplet itself was out of scope for session 1.** This document
> covers bringing the stack up once a host exists; provisioning, DNS, TLS, and
> firewall configuration are not covered and are not done.

---

## What the stack contains

| Service | Image | Host binding | mem_limit |
|---|---|---|---|
| web | resgridllc/resgridwebcore:0.6.70 | **0.0.0.0:5151** | 768m |
| api | resgridllc/resgridwebservices:0.6.70 | **0.0.0.0:5152** | 768m |
| events | resgridllc/resgridwebevents:0.6.70 | **0.0.0.0:5153** | 512m |
| worker | resgridllc/resgridworkersconsole:0.6.70 | — | 768m |
| db | SQL Server 2019 Express (built from `./db`) | 127.0.0.1:5157 | 2560m |
| redis | redis:alpine | 127.0.0.1:5158 | 256m |
| rabbitmq | rabbitmq:3 | 127.0.0.1:5159 | 512m |
| mongodb | mongo:4.4.18 | 127.0.0.1:27017 | 512m |
| mailpit | axllent/mailpit | 127.0.0.1:8025 — **profile `mailpit`, off by default** | 128m |
| nginx | nginx:1.15-alpine | 80, 443 — defined but unconfigured | 128m |
| certbot | certbot/certbot | — defined but unconfigured | 128m |

Total of all limits: **~6.9 GB**, so size the host at **8 GB minimum**.
`mem_limit` is a ceiling, not a reservation — real usage will be lower, which is
what `RESOURCE-NOTES.md` exists to capture.

Removed relative to upstream: the `elk` service (~2 GB) and the RabbitMQ
management UI. The `tracking` profile is not enabled.

### Network exposure — read this before pointing DNS at the host

Only **web, api, and events** are published on all interfaces. Everything else
binds to `127.0.0.1` and is reachable only from the host itself or through an
SSH tunnel. Upstream published SQL Server, Redis, RabbitMQ, and MongoDB on
`0.0.0.0`; on an internet-facing host that is an unauthenticated Mongo and a
passwordless Redis open to the world.

Note that **Docker's iptables rules bypass `ufw`** — a host firewall does not
protect a published container port. The binding in the compose file is the
control that matters.

Admin access to the loopback-bound services goes over SSH:

```bash
ssh -L 5157:127.0.0.1:5157 <user>@<host>    # SQL Server
ssh -L 8025:127.0.0.1:8025 <user>@<host>    # Mailpit UI
```

**Still unresolved:** web/api/events serve **plaintext HTTP**. Login credentials
and API tokens travel in the clear. nginx and certbot are defined but
unconfigured, and TLS was explicitly out of scope for session 1. Until TLS
terminates in front of these, restrict access at the cloud firewall or keep the
host off public DNS.

## Prerequisites

- A Linux host with **8 GB RAM minimum** (see totals above) and Docker Engine +
  Compose v2 (`docker compose version` ≥ 2.x). The compose file uses YAML merge
  keys, service profiles, and `${VAR:?message}` interpolation — all v2 features.
- The checkout on the host, with `Docker/.env` created there. `.env` is
  gitignored and never travels through the repo.

## Step 1 — Generate the OIDC certificates

The api and events services need an encryption certificate and a signing
certificate, supplied as **base64 of a PFX with an empty password**. The loader
is `new X509Certificate2(Convert.FromBase64String(...))` with no password
argument, so a password-protected PFX throws at startup.

Both services must receive the **same** pair — events validates tokens issued by
api using the signing certificate.

> Upstream ships working private keys for these inline in `resgrid.env`. They are
> published in a public repository, so anyone can forge tokens with them. This
> fork removed them. Generate your own.

```bash
for kind in encryption signing; do
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$kind.key" -out "$kind.crt" -subj "/CN=RedCap OIDC ${kind}"
  openssl pkcs12 -export -out "$kind.pfx" -inkey "$kind.key" -in "$kind.crt" -passout pass:
  echo "${kind}: $(base64 -w0 "$kind.pfx")"
done
shred -u encryption.* signing.*    # or rm -f, but do not leave these lying around
```

Paste each string into `.env` on a single line, unquoted.

<details>
<summary>Generating from a Windows workstation instead</summary>

```powershell
$enc = New-SelfSignedCertificate -Subject "CN=RedCap OIDC Encryption" `
  -KeyExportPolicy Exportable -KeyUsage KeyEncipherment,DataEncipherment `
  -NotAfter (Get-Date).AddYears(10) -CertStoreLocation Cert:\CurrentUser\My `
  -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider"
[Convert]::ToBase64String($enc.Export('Pfx'))

$sig = New-SelfSignedCertificate -Subject "CN=RedCap OIDC Signing" `
  -KeyExportPolicy Exportable -KeyUsage DigitalSignature `
  -NotAfter (Get-Date).AddYears(10) -CertStoreLocation Cert:\CurrentUser\My `
  -Provider "Microsoft Enhanced RSA and AES Cryptographic Provider"
[Convert]::ToBase64String($sig.Export('Pfx'))
```

`.Export('Pfx')` with no argument produces a password-less PFX. Remove the certs
from `Cert:\CurrentUser\My` afterward, and do not paste the base64 into chat,
tickets, or an AI session — it is a private key.
</details>

## Step 2 — Fill in `.env`

```bash
cp .env.example .env
```

Replace every `CHANGEME_*`. Deliberately leave blank:

- **Sentry DSNs** — blank disables Sentry cleanly; a literal `CHANGEME_...`
  throws at logger initialization.
- **SignalWire** — out of scope, and filling them in makes the stack capable of
  sending real SMS.
- **SMTP** — the relay has not been chosen. Blank means mail fails closed.

Leave `DO_NOT_BROADCAST=true`. It blocks every outbound path regardless of
provider config, and it is the only thing standing between a test dispatch and
paging real members.

Generating values:

```bash
openssl rand -base64 32 | tr -d '/+=$'
```

Two gotchas:

- A literal `$` in any value must be doubled to `$$`. Compose interpolates
  `.env` values, so `Pa$$w0rd` becomes `Pa`.
- The SQL Server `sa` password must satisfy SQL Server's own policy — 8+
  characters, at least three of uppercase / lowercase / digit / symbol — or the
  db container exits at startup.

Confirm `.env` can never be committed:

```bash
git check-ignore -v .env      # must print a matching rule
```

## Step 3 — Validate before starting

```bash
docker compose config >/dev/null && echo OK
```

Fails loudly and names the variable if a required value is missing from `.env`,
which is intended — better than booting with an empty password.

## Step 4 — Bring it up

```bash
docker compose up -d
docker compose logs -f worker
```

Expect a **slow first start**. Ordering is enforced by `WAIT_HOSTS`: db, redis,
rabbitmq, and mongo must accept connections before the app services begin. On
top of that:

- `db` sleeps 90s before creating the databases (`db/initdbs.sh`).
- `worker` waits an extra 90s (`WAIT_AFTER`) and, with `RESGRID__DODBUPGRADE=true`,
  runs the schema upgrade. It must finish before web/api are usable.
- `events` waits an extra 120s.

Five to ten minutes to a healthy stack on first run is normal. Watch the worker
log until the database upgrade completes.

## Step 5 — Verify

1. **Web UI** — `http://<host>:5151`. Complete setup; create a test department
   and admin user. **Do not use department 1** — upstream's
   `BypassDoNotBroadcastDepartments` defaults to `{1}`, so department 1 sends
   outbound messages even with `DoNotBroadcast` on.
2. **API** — `http://<host>:5152` responds.
3. **Memory** — record a snapshot into `RESOURCE-NOTES.md`:
   ```bash
   docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}"
   ```
   Take one after the stack has idled a few minutes, and one under the setup
   work. Record both.
4. **`mem_limit` applied** — the `LIMIT` half of `MemUsage` should show the
   configured cap, not total host RAM. If it shows host RAM, the limits are not
   being applied (see troubleshooting).

### Testing email without sending any

Only when you are ready, and with a department that is **not** department 1 and
contains only addresses you control:

```bash
docker compose --profile mailpit up -d
```

Set `SMTP_HOST=mailpit`, `SMTP_PORT=1025`, and `DO_NOT_BROADCAST=false` in
`.env`, then `docker compose up -d` to apply. Trigger a test call/dispatch and
read the message at `http://127.0.0.1:8025` **through an SSH tunnel** — the UI is
unauthenticated and exposes password-reset links.

Set `DO_NOT_BROADCAST=true` again when finished.

## Troubleshooting

**Every app service hangs, then dies at `WAIT_TIMEOUT`.**
Something in `WAIT_HOSTS` never opened. Check `docker compose ps` for a
dependency that is restarting. Upstream waited on RabbitMQ port **15672** (the
management UI); this fork runs plain `rabbitmq:3`, which has no management
plugin, so the waits target **5672**. Do not reintroduce a wait on 15672 while
running the plain image.

**`db` restarts in a loop.**
Almost always the `sa` password failing SQL Server's complexity policy — the
error is in `docker compose logs db`. Otherwise check that
`Docker/docker-data/sql/{data,log,backup}` are writable by the container.

**Databases never get created / login failures after changing a password.**
`db/initdbs.sh` reads `$SA_PASSWORD`. Mongo and RabbitMQ create their users on
the **first start of an empty data directory only** — changing `MONGO_ROOT_*` or
`RABBITMQ_*` after the first bring-up has no effect. Reset with
`docker compose down -v` and clear `docker-data/mongo/`.

**No application logs anywhere.**
`ErrorLoggerType=1` (Sentry) with a blank DSN disables the Sentry SDK, and that
path has no console sink. Set
`RESGRID__SystemBehaviorConfig__ErrorLoggerType=2` in `resgrid.env` for console
logging while debugging, then set it back.

**Email silently does nothing.**
Expected until SMTP is configured — blank `SMTP_HOST` leaves the default
`localhost:25`, where nothing is listening, so mail fails closed. Also check
`DO_NOT_BROADCAST`, which blocks mail before the SMTP layer is reached.

**`docker stats` shows the host's total RAM as the limit.**
`mem_limit` is honored by `docker compose` in non-swarm mode, which is how this
stack runs. Deployed with `docker stack deploy` (swarm), `mem_limit` is ignored
and you need `deploy.resources.limits.memory` instead.

**A service is OOM-killed (exit code 137).**
Raise that service's `mem_limit` and record the change and its trigger in
`RESOURCE-NOTES.md` — a limit that had to be raised is the most useful number on
that page.

## Before real members depend on this

Not done, and not in scope for session 1. Track separately:

- [ ] TLS in front of web/api/events; stop serving credentials over plaintext.
- [ ] A real SMTP relay configured, and `mailpit` confirmed **not** running.
- [ ] `DO_NOT_BROADCAST=false` only after the roster is verified.
- [ ] Department 1 not in use, or `BypassDoNotBroadcastDepartments` overridden.
- [ ] Every `CHANGEME_*` replaced, and any credential that was ever pasted
      somewhere it should not have been rotated.
- [ ] Backups for `docker-data/sql/` and `docker-data/mongo/`.

## Teardown

```bash
docker compose down          # keep data
docker compose down -v       # also drop volumes; next start re-inits Mongo/Rabbit users
```

SQL Server data lives in bind mounts under `docker-data/sql/`, so `-v` does not
clear it. Delete those directories by hand for a clean slate.
