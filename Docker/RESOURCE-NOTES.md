# RedCap — Container Resource Notes

Per-container memory measurements from the trimmed local stack. This is the input
to the droplet sizing decision, so record real numbers, not estimates.

## Status: NOT YET MEASURED

Nothing has been deployed yet. The limits below are configured values, not
observations.

Limits are sized for an **8 GB** droplet and total **6912 MB** (**7040 MB** with
Mailpit), leaving roughly 900 MB for the host. The first droplet had 3.82 GB and
its limits were cut to 4448 MB, still more than its RAM. It was destroyed before
anything was measured, and the limits went back to their session-spec values for
its replacement.

## How to capture

From the workstation, against the droplet:

```bash
docker --context redcap-prod stats --no-stream \
  --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}"
```

Also capture host-level memory, which includes the OS and Docker itself:

```bash
ssh redcap-prod "free -h; cat /proc/swaps"
```

Take **two** snapshots and record both:

1. **Idle** — stack up, nobody logged in, several minutes after the worker
   finished the database upgrade.
2. **Under test** — while completing setup and running a test call/dispatch.

Note that `mailpit` sits behind a profile, so it appears only when started with
`--profile mailpit` — which this first deployment does, since it is the mail
target. It should come out of the topology once a real relay exists.

The `MemUsage` column reads `used / limit`. Confirm the limit matches the
configured cap — if it shows the host's total RAM instead, `mem_limit` is not
being applied and the numbers below are meaningless.

## Configured limits

Values used for the earlier 3.82 GB droplet in brackets.

| Service | mem_limit | Notes |
|---|---|---|
| db | 2560m [2048m] | `MSSQL_MEMORY_LIMIT_MB=2048` [1024] keeps SQL Server inside the container limit. Never below 2048m: SQL Server refuses to start under ~2000MB. |
| worker | 768m [448m] | Runs the `DODBUPGRADE` schema migration, the expected memory peak of the bring-up. |
| web | 768m [384m] | |
| api | 768m [384m] | |
| events | 512m [320m] | |
| mongodb | 512m [320m] | |
| rabbitmq | 512m [320m] | Plain `rabbitmq:3`; the management plugin (~100m) was dropped. |
| redis | 256m [96m] | |
| nginx | 128m [64m] | Inert; holding 80/443 for future TLS. |
| certbot | 128m [64m] | Inert. |
| **Subtotal (default)** | **6912m** [4448m] | |
| mailpit | 128m [96m] | Profile-gated; running for this deployment as the mail target. |
| **Total (with mailpit)** | **7040m** [4544m] | Ceilings, not expected usage. |

Removed relative to upstream: `elk` (sebp/elk), which alone wanted roughly 2 GB.

## Measured — idle

_Fill in after bring-up. Date, Docker version, and host OS matter; record them._

Captured: _(date)_ · Host: redcap-prod, Ubuntu 24.04, 8 GB · Docker _(version)_ · Swap: _(size / in use)_

| Service | Mem usage | Limit | % of limit | CPU % |
|---|---|---|---|---|
| db | | 2560m | | |
| worker | | 768m | | |
| web | | 768m | | |
| api | | 768m | | |
| events | | 512m | | |
| mongodb | | 512m | | |
| rabbitmq | | 512m | | |
| redis | | 256m | | |
| mailpit | | 128m | | |
| nginx | | 128m | | |
| certbot | | 128m | | |
| **Total** | | **7040m** | | |

Host-level (`free -h`): total ___ / used ___ / available ___ / swap used ___

## Measured — under test (setup + test dispatch)

Captured: _(date)_

| Service | Mem usage | Limit | % of limit | CPU % |
|---|---|---|---|---|
| db | | 2560m | | |
| worker | | 768m | | |
| web | | 768m | | |
| api | | 768m | | |
| events | | 512m | | |
| mongodb | | 512m | | |
| rabbitmq | | 512m | | |
| redis | | 256m | | |
| mailpit | | 128m | | |
| **Total** | | | | |

Host-level (`free -h`): total ___ / used ___ / available ___ / swap used ___

## Limits that had to be changed

Record any service that was OOM-killed (exit code 137) or had to be raised, with
the new value and what triggered it. A limit that needed raising is the most
useful number on this page.

| Service | From | To | Why |
|---|---|---|---|
| | | | |

## Droplet sizing conclusion

_Write this once both snapshots exist._ Points to cover:

- Peak total across all containers, plus headroom for the host OS and Docker
  itself (budget ~1 GB).
- Whether nginx/certbot stay in the deployed topology (they are inert locally but
  will be real once TLS is configured — out of scope for session 1).
- Confirming `mailpit` is absent (it is profile-gated, so this should be true by
  default — verify rather than assume). It captures mail instead of delivering
  it, so leaving it as the mail path would silently swallow every activation
  email.
- Headroom for a staging environment if one is added later, per the current plan
  of a single environment now with staging to follow.
- Whether `db` stays containerized or moves to a managed database, which would
  take ~2.5 GB off the droplet.
