# RedCap — Container Resource Notes

Per-container memory measurements from the trimmed local stack. This is the input
to the droplet sizing decision, so record real numbers, not estimates.

## Status: NOT YET MEASURED

Nothing has been deployed yet. The limits below are configured values, not
observations.

**The droplet is smaller than the stack was originally provisioned for.**
`redcap-prod` is 2 vCPU / **3.82 GB RAM** / 113 GB disk (Ubuntu 24.04.4). The
original limits totalled 6.9 GB — about 1.8× the droplet's RAM — so they were
retuned down to **4448 MB** of ceilings.

That total still exceeds physical RAM, deliberately. `mem_limit` is a
per-container ceiling that stops one service starving the others, not a
reservation. What has to fit is *combined actual usage*, projected at
**~2.5–2.8 GB** against 3.82 GB. The tables below exist to replace that
projection with measurements.

`db` is pinned at 2048m and **cannot go lower** — SQL Server refuses to start
when its container limit is under ~2000MB. If the stack does not fit, the
remaining move is resizing the droplet, not shaving limits.

## How to capture

From the workstation, against the droplet:

```bash
docker --context redcap-prod stats --no-stream \
  --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}"
```

Also capture host-level memory, since the overcommit means host pressure matters
more than any single container's percentage:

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

Retuned for the 3.82 GB droplet. Original session-spec values in brackets.

| Service | mem_limit | Notes |
|---|---|---|
| db | 2048m [2560m] | **Floor — cannot go lower.** SQL Server refuses to start below ~2000MB. `MSSQL_MEMORY_LIMIT_MB=1024` [2048] keeps the buffer pool inside the container limit; without it SQL Server sizes to host RAM and gets OOM-killed. |
| worker | 448m [768m] | Highest app service — runs the `DODBUPGRADE` schema migration, the memory peak of the bring-up. |
| web | 384m [768m] | |
| api | 384m [768m] | |
| events | 320m [512m] | |
| mongodb | 320m [512m] | |
| rabbitmq | 320m [512m] | Plain `rabbitmq:3`; the management plugin (~100m) was dropped. |
| redis | 96m [256m] | |
| nginx | 64m [128m] | Inert; holding 80/443 for future TLS. |
| certbot | 64m [128m] | Inert. |
| **Subtotal (default)** | **4448m** | |
| mailpit | 96m [128m] | Profile-gated; running for this deployment as the mail target. |
| **Total (with mailpit)** | **4544m** | Ceilings, not expected usage — see above. |

Removed relative to upstream: `elk` (sebp/elk), which alone wanted roughly 2 GB.

Against 3.82 GB of host RAM, the default-profile ceilings overcommit by ~537 MB
and the mailpit-inclusive total by ~633 MB. A swap file covers that; see
[`README-BRINGUP.md`](README-BRINGUP.md).

## Measured — idle

_Fill in after bring-up. Date, Docker version, and host OS matter; record them._

Captured: _(date)_ · Host: redcap-prod, Ubuntu 24.04.4, 2 vCPU / 3.82 GB ·
Docker 29.7.1 · Swap: _(size / in use)_

| Service | Mem usage | Limit | % of limit | CPU % |
|---|---|---|---|---|
| db | | 2048m | | |
| worker | | 448m | | |
| web | | 384m | | |
| api | | 384m | | |
| events | | 320m | | |
| mongodb | | 320m | | |
| rabbitmq | | 320m | | |
| redis | | 96m | | |
| mailpit | | 96m | | |
| nginx | | 64m | | |
| certbot | | 64m | | |
| **Total** | | **4544m** | | |

Host-level (`free -h`): total ___ / used ___ / available ___ / swap used ___

## Measured — under test (setup + test dispatch)

Captured: _(date)_

| Service | Mem usage | Limit | % of limit | CPU % |
|---|---|---|---|---|
| db | | 2048m | | |
| worker | | 448m | | |
| web | | 384m | | |
| api | | 384m | | |
| events | | 320m | | |
| mongodb | | 320m | | |
| rabbitmq | | 320m | | |
| redis | | 96m | | |
| mailpit | | 96m | | |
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
