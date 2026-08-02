# RedCap — Container Resource Notes

Per-container memory measurements from the trimmed local stack. This is the input
to the droplet sizing decision, so record real numbers, not estimates.

## Status: NOT YET MEASURED

The session that produced the trimmed stack had **no Docker runtime on the
workstation** (no Docker Desktop, no WSL2), so bring-up could not be executed and
no measurements exist yet. The configured limits below are the starting values
from the session spec, not observations.

Fill in the tables after a bring-up per [`README-BRINGUP.md`](README-BRINGUP.md).

## How to capture

Bring the stack up, let it settle for a few minutes, then:

```bash
docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}"
```

Take **two** snapshots and record both:

1. **Idle** — stack up, nobody logged in, several minutes after the worker
   finished the database upgrade.
2. **Under test** — while completing setup and running the test call/dispatch
   that lands an email in Mailpit.

The `MemUsage` column reads `used / limit`. Confirm the limit matches the
configured cap — if it shows the host's total RAM instead, `mem_limit` is not
being applied and the numbers below are meaningless.

## Configured limits

| Service | mem_limit | Notes |
|---|---|---|
| db | 2560m | Plus `MSSQL_MEMORY_LIMIT_MB=2048` so SQL Server caps its own buffer pool below the container limit. Without it SQL Server sizes to host RAM and gets OOM-killed. |
| web | 768m | |
| api | 768m | |
| worker | 768m | |
| events | 512m | |
| mongodb | 512m | |
| rabbitmq | 512m | Plain `rabbitmq:3`; the management plugin (~100m) was dropped. |
| redis | 256m | |
| mailpit | 128m | Local testing only. |
| nginx | 128m | Defined but unconfigured for local use. |
| certbot | 128m | Defined but unconfigured for local use. |
| **Total** | **~6.9 GB** | Ceiling, not expected usage. |

Removed relative to upstream: `elk` (sebp/elk), which alone wanted roughly 2 GB.

## Measured — idle

_Fill in after bring-up. Date, Docker version, and host OS matter; record them._

Captured: _(date)_ · Docker: _(version)_ · Host: _(OS / RAM)_

| Service | Mem usage | Limit | % of limit | CPU % |
|---|---|---|---|---|
| db | | 2560m | | |
| web | | 768m | | |
| api | | 768m | | |
| worker | | 768m | | |
| events | | 512m | | |
| mongodb | | 512m | | |
| rabbitmq | | 512m | | |
| redis | | 256m | | |
| mailpit | | 128m | | |
| nginx | | 128m | | |
| certbot | | 128m | | |
| **Total** | | **~6.9 GB** | | |

## Measured — under test (setup + test dispatch)

Captured: _(date)_

| Service | Mem usage | Limit | % of limit | CPU % |
|---|---|---|---|---|
| db | | 2560m | | |
| web | | 768m | | |
| api | | 768m | | |
| worker | | 768m | | |
| events | | 512m | | |
| mongodb | | 512m | | |
| rabbitmq | | 512m | | |
| redis | | 256m | | |
| mailpit | | 128m | | |
| **Total** | | | | |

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
- Whether `mailpit` is dropped in the deployed topology. It must be: it captures
  mail instead of delivering it, so leaving it in a deployed environment would
  silently swallow every activation email.
- Whether `db` stays containerized or moves to a managed database, which would
  take ~2.5 GB off the droplet.
