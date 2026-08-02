# RedCap — Deploying to `redcap-prod`

The stack is deployed to a DigitalOcean droplet through the **`redcap-prod`
Docker context**. Every command runs from this repo's `Docker/` directory on the
workstation, and targets the droplet's daemon over SSH:

```bash
docker --context redcap-prod compose <command>
```

There is no local bring-up. Nothing runs on the workstation.

**Status: not yet deployed end-to-end.** Treat troubleshooting below as predicted
failure modes and correct this file as you go.

---

## The single most important gotcha: where `.env` lives

**`Docker/.env` lives on the WORKSTATION, in this repo — not on the droplet.**

Compose interpolates `${VAR}` **client-side**, before anything is sent to the
remote daemon. It reads `.env` from the directory containing the compose file.
The droplet never sees the file; it only receives the already-substituted values
as container environment variables.

So: fill in `Docker/.env` here, in this checkout. It is gitignored. Putting one
on the droplet instead has no effect at all, and the deploy will fail on missing
required variables.

## Droplet facts

| | |
|---|---|
| Host | Ubuntu 24.04.4 LTS, 2 vCPU, **3.82 GB RAM**, 113 GB disk |
| Docker | Engine 29.7.1, Compose v5.3.1 |
| SSH user | `deploy` (member of `docker`, **no passwordless sudo**) |
| Firewall | **22 / 80 / 443 only** |

### Memory: this droplet is small for this stack

Configured ceilings total **4448 MB** against **3.82 GB** of RAM. That
overcommit is deliberate — `mem_limit` is a per-container ceiling that stops one
service starving the others, not a reservation. Expected combined usage is
**~2.5–2.8 GB**.

| Service | mem_limit | Note |
|---|---|---|
| db | 2048m | **Floor, not a choice.** SQL Server refuses to start when its container limit is below ~2000MB. `MSSQL_MEMORY_LIMIT_MB=1024` keeps the buffer pool well inside it. |
| worker | 448m | Highest of the app services — it runs the `DODBUPGRADE` schema migration, the memory peak of the whole bring-up. |
| web / api | 384m each | |
| events / mongodb / rabbitmq | 320m each | |
| redis | 96m | |
| mailpit | 96m | Profile-gated, off by default. |
| nginx / certbot | 64m each | Inert; holding 80/443 for future TLS. |

**Add swap before deploying.** The droplet has none, so a spike during the schema
migration becomes an OOM kill rather than a slowdown. Requires root, so this is
an operator step:

```bash
sudo fallocate -l 4G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab   # persist across reboot
free -h                                                       # confirm
```

If the stack turns out not to fit, the honest fix is resizing the droplet to
8 GB rather than shaving limits further — `db` is already at its floor.

### Network exposure

Only **22, 80, and 443** are open. Everything the stack publishes on 5151/5152/
5153/8025 and the loopback-bound infrastructure ports is unreachable from the
internet **by design**. Do not open firewall ports or add public bindings to make
verification easier — use a tunnel.

`nginx` claims 80/443, the only app-facing ports the firewall allows. It is
currently unconfigured (its `nginx-conf` volume starts empty, so it serves no
server blocks). It is holding the ports for the TLS work that was out of scope
for session 1.

## Step 1 — Generate the OIDC certificates

Two certificates, supplied as **base64 of a PFX with an empty password**. The
loader is `new X509Certificate2(Convert.FromBase64String(...))` with no password
argument, so a password-protected PFX throws at startup. api and events must
receive the **same** pair — events validates tokens api issued.

> Upstream ships working private keys for these inline in `resgrid.env`. They are
> published in a public repository, so anyone can forge tokens with them. This
> fork removed them.

```bash
for kind in encryption signing; do
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$kind.key" -out "$kind.crt" -subj "/CN=RedCap OIDC ${kind}"
  openssl pkcs12 -export -out "$kind.pfx" -inkey "$kind.key" -in "$kind.crt" -passout pass:
  echo "${kind}: $(base64 -w0 "$kind.pfx")"
done
shred -u encryption.* signing.*
```

<details>
<summary>From Windows PowerShell instead</summary>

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
</details>

**These are private keys.** They go into `Docker/.env` and nowhere else — not
into chat, tickets, commit messages, or an AI session.

## Step 2 — Fill in `Docker/.env` (on the workstation)

```bash
cp .env.example .env
```

Replace every `CHANGEME_*`. For this first deployment:

- **SMTP → Mailpit.** Set `SMTP_HOST=mailpit` and `SMTP_PORT=1025`. No real
  relay yet, so mail is captured rather than delivered.
- **Sentry, SignalWire** — leave blank. A literal `CHANGEME_...` in a Sentry DSN
  throws at logger initialization.
- **`DO_NOT_BROADCAST=true`** until you are ready for the email test.

Gotchas: a literal `$` must be doubled to `$$` (Compose interpolates `.env`), and
the SQL `sa` password must satisfy SQL Server's policy — 8+ characters, three of
uppercase / lowercase / digit / symbol — or the db container exits at startup.

```bash
git check-ignore -v .env      # must print a matching rule
```

## Step 3 — Validate

```bash
docker --context redcap-prod compose config >/dev/null && echo OK
```

Names the offending variable if anything required is missing, rather than
deploying with an empty password.

## Step 4 — Deploy

```bash
docker --context redcap-prod compose --profile mailpit up -d
docker --context redcap-prod compose logs -f worker
```

`--profile mailpit` is required — Mailpit is off by default and is the mail
target for this deployment. The `db` image builds from `./db`; the build context
is uploaded from the workstation and built on the droplet.

Expect a **slow first start** (5–10 minutes). `WAIT_HOSTS` gates the app services
on db/redis/rabbitmq/mongo; `db` sleeps 90s before creating databases; `worker`
waits a further 90s then runs the schema upgrade; `events` waits 120s. Watch the
worker log until the upgrade finishes.

## Step 5 — Verify over an SSH tunnel

Nothing is publicly reachable. Open a tunnel from the workstation:

```bash
ssh -L 5151:localhost:5151 -L 8025:localhost:8025 redcap-prod
```

Leave it open, then in a browser:

1. **Web UI** — http://localhost:5151. Complete setup; create a test department
   and admin user. **Do not use department 1** — upstream's
   `BypassDoNotBroadcastDepartments` defaults to `{1}`, so department 1 sends
   outbound messages even with `DoNotBroadcast` on.
2. **Email test** — set `DO_NOT_BROADCAST=false` in `.env`, re-run the `up -d`
   from step 4 to apply, trigger a test call/dispatch, then open Mailpit at
   http://localhost:8025. Set it back to `true` afterwards.
   Mailpit's UI is unauthenticated and shows password-reset links — that is why
   it is loopback-bound and reached only through the tunnel.
3. **Memory** — record into `RESOURCE-NOTES.md`:
   ```bash
   docker --context redcap-prod stats --no-stream \
     --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}"
   ```

## Data and backups

State lives in named volumes on the droplet (`redcap_mssql-data`,
`redcap_mongo-data`, …), not in bind mounts. They survive
`compose down` but **not** `compose down -v`.

```bash
docker --context redcap-prod volume ls
docker --context redcap-prod run --rm \
  -v redcap_mssql-data:/d -v /backup:/b alpine tar czf /b/mssql.tgz /d
```

There is no backup schedule yet. Set one up before this holds anything real.

## Troubleshooting

**A container is OOM-killed (exit 137).** The expected failure on this droplet.
Check `docker --context redcap-prod compose ps` and the exit code. Confirm swap
is active (`ssh redcap-prod free -h`). Raise that service's `mem_limit` and
record the change and its trigger in `RESOURCE-NOTES.md`. If `db` is the victim,
the droplet needs resizing — it is already at its floor.

**`db` restarts in a loop.** Either the `sa` password fails SQL Server's
complexity policy, or the container limit is below ~2000MB. Both appear in
`docker --context redcap-prod compose logs db`.

**Every app service hangs then dies at `WAIT_TIMEOUT`.** Something in
`WAIT_HOSTS` never opened. Note the waits target RabbitMQ's AMQP port **5672**,
not the management port 15672 — this fork runs plain `rabbitmq:3`, which has no
management plugin.

**Mount errors mentioning a Windows path.** A bind mount crept back into the
compose file. Relative bind sources resolve against the *workstation* and are
meaningless to the droplet's daemon. Use named volumes.

**Mongo/RabbitMQ credential changes have no effect.** Both create their users on
first start of an empty volume only. Reset with `compose down -v` (destroys data).

**No application logs.** `ErrorLoggerType=1` (Sentry) with a blank DSN disables
the SDK, and that path has no console sink. Set
`RESGRID__SystemBehaviorConfig__ErrorLoggerType=2` in `resgrid.env` for console
logging while debugging.

## Before real members depend on this

- [ ] TLS terminating at nginx; stop serving credentials over plaintext HTTP.
- [ ] A real relay replacing Mailpit, and Mailpit confirmed **not running**.
- [ ] `DO_NOT_BROADCAST=false` only after the roster is verified.
- [ ] Department 1 unused, or `BypassDoNotBroadcastDepartments` overridden.
- [ ] Backups scheduled for the `redcap_mssql-data` and `redcap_mongo-data` volumes.
- [ ] Droplet resized if `RESOURCE-NOTES.md` shows sustained pressure.
