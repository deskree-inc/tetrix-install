# Tetrix Enterprise installers

Public installers for **Tetrix Enterprise**: Docker Compose (this repository)
and Helm via a published OCI chart. You do **not** need access to any other
Deskree GitHub repository.

Latest published release: **1.1.42**
([GitHub Release](https://github.com/deskree-inc/tetrix-install/releases/tag/v1.1.42)).
1.1.42 matches Helm chart 1.1.42, a maintenance release that prepares installs for an upcoming
update. Every Docker Compose image pin is exactly the one 1.1.41 shipped, and so are the compose
file and every script a customer runs. No migration, no new settings, no permission changes.
No manual steps are needed. In 1.1.42:

- **Helm: the in-app updater is ready for the next release.** Updating to 1.1.42 installs a newer
  platform updater (`sha-a4419ad`, was `sha-17c99cc`) and records a small marker that the next
  release checks before it updates your install. Install 1.1.42 before that release arrives;
  updating from 1.1.28 or later is supported. The updater updates itself during the update. The
  chart adds one ConfigMap, `<release>-name-family`, and a metadata label on each chart object. No
  object is renamed or recreated. Every other image is unchanged from 1.1.41.
- **Helm: clearer chart comments.** Comments in the chart's values and templates were rewritten in
  plain language. No setting or default changed.
- **Helm rollback:** rolling back to 1.1.41 removes the marker again, and the next release will ask
  you to update to 1.1.42 first.
- **Docker Compose:** no image changes.

1.1.41 (published) matches Helm chart 1.1.41, a maintenance release that prepared installs for an
upcoming update. Every Docker Compose image pin is exactly the one 1.1.40 shipped. No migration, no
new settings, no permission changes. In 1.1.41:

- **Helm: the in-app updater is ready for the next release.** Updating to 1.1.41 installs a newer
  platform updater (`sha-17c99cc`, was `sha-349d602`), which the next release needs to update an
  install in place. Install 1.1.41 before that release arrives; updating from 1.1.28 or later is
  supported. The updater updates itself during the update. Every other image is unchanged from
  1.1.40.
- **Tetrix Cloud: steadier pack connections.** The proxy that carries pack network traffic on
  Tetrix Cloud VMs now has CPU and memory limits sized to the plan, like every other service. It
  restarts during the update, so a pack running at that moment loses its open connections for up
  to 30 seconds.
- **Docker Compose:** no image changes.

1.1.40 (published) matches Helm chart 1.1.40 and moves the daemon/remote to `sha-c97172b` and the
collectors and pack runner to `sha-6163252`. No migration; two new optional daemon env keys. In
1.1.40:

- **Syncs no longer stall on the search index as it grows.** The keyword index (Meilisearch) made
  every metadata key filterable and kept facet search on, so each write rebuilt a filter table per
  key, and a write took longer the bigger the index got. On a large install, writes reached the
  daemon's 30 s wait and every sync failed. The daemon now makes only `type`, `origin_type`,
  `org_id`, `category_ids` and the metadata keys in `MEILI_FILTERABLE_METADATA_KEYS` filterable
  (default `provider,service,region,language,file,natural_key`), turns facet search off, and waits
  up to `MEILI_TASK_TIMEOUT` (default 120 s) for a write. A filter on any other metadata key is
  applied to the hits after the search: best-effort on keyword search, exact on vector search and
  in `list_entities` (tetrix-ee#269).
- **The code index writes in slices and retries a slow write as a slice.** It used to fall back to
  one write per item when the search index was slow; it now retries the 50-item slice with
  back-off and splits it only to isolate a bad item (tetrix-collectors#1727).
- **Upgrade note:** the new daemon's first start changes the search index settings, so
  Meilisearch rebuilds the index once and holds writes until it finishes. Measured at about one
  minute for 69k entities. Upgrade the daemon and the collectors together, as this release does.
- **Helm only:** the bundled Meilisearch memory limit is 4Gi (was 2Gi), so its cache can hold a
  large index. This Compose bundle sets no memory limit on Meilisearch.

1.1.39 (published) matches Helm chart 1.1.39 and keeps every first-party image pin 1.1.38 shipped:
no image had a newer runtime build. No migration; one new optional `.env` key,
`COMPOSE_PROJECT_NAME`. In 1.1.39:

- **A failed first vault setup no longer loses the vault's keys.** `vault operator init` returns
  the only copy of the unseal key and root token. `vault-init.sh` used to hold them until the end
  of its run, so a failure in between (in Kubernetes, a DNS lookup on a new cluster) left a vault
  nobody could unseal, and every retry stopped at "initialized outside this stack". The keys are
  now written to `vault.env` right after init, and a re-run reads them back. The Helm chart gets
  the same fix in its vault-init Job.
- **`setup.sh`** checks for `envsubst` before it changes anything, refuses a new install that
  would share another install's Docker volumes (set `COMPOSE_PROJECT_NAME` to run two side by
  side), and no longer prints "Stack is starting" when `docker compose up -d` failed, for example
  on an image pull. The 0.9.x object-store refusal says how to get the migration tool.
- **`download.sh --latest`** installs the newest release without a version or checksum.

1.1.38 (published) matches Helm chart 1.1.38 and is a Helm-only fix. Every first-party image pin
is exactly the one 1.1.37 shipped, and so are the compose file, the env and every script a
customer runs. Only `VERSION` and these notes differ, so that the two installers keep one shared
number. There is no migration and no new env. In 1.1.38:

- **A Helm install with many settings switched on can be upgraded again.** Helm stores one release
  as `base64(gzip(json(release)))` in a single Kubernetes Secret, and Kubernetes caps a Secret's
  data at 1,048,576 bytes. Chart 1.1.37 crossed that cap, and `helm upgrade` refused with
  `Secret "sh.helm.release.v1.<release>.vNNN" is invalid: data: Too long` — the install could not
  be moved at all. Chart 1.1.38 stops packaging seven files no template reads (Python bytecode
  caches, a live-proof script, a CI-only deploy helper and the three local-development values
  overlays). On the worst-case values profile that takes the stored release from 1,064,330 bytes,
  measured on the published 1.1.37 chart, down to 990,062, and two new CI gates keep it under
  budget. **Docker Compose installs were never affected**: Compose keeps no release Secret.

In 1.1.37 (published), which moved the collectors and the pack runner to `sha-1361407` and the
front-end to `sha-02d1f72`:

- **A pack runner no longer exits 3 and restarts after a create session** (tetrix-collectors#1692,
  fixing #1684). After a create session's final validate the collectors API hangs up, the peer
  resets the connection, and the runner's recycle check mistook its own connection for a descriptor
  the pack had leaked. Nothing was leaked, but the pool lost a runner each time. This bundle dials
  the runner directly, so it was affected.
- **A healthy sync is no longer refused `sandbox_limit: disk`** (#1685, fixing #1683). The
  `/scratch` check read a pack process whose `/proc` file-descriptor table the kernel briefly hides
  as a full disk. It now re-reads it; a process that stays unreadable is still refused.
- **A failed recycle `fds` check names each unexplained descriptor** — kind, state and port, never
  a path or a peer address (#1687) — so the next occurrence can be diagnosed from the log.
- **A late probe pass is audited** (#1677): a probe that outruns its 30 s wait and comes back a
  pass over a `pending` or `failed` one now emits the same `source_pack.updated` event as the
  in-request lift. The verdict was already recorded; only the audit was missing.
- **Add data source offers a pack that declares no auth mode** (tetrix-front-end#386,
  tetrix-collectors#1679). The picker hid any catalog entry with an empty `auth_modes`, so a pack
  built with the SDK could be added and never offered. #1680 is the SDK half: the scaffold names a
  mode and the manifest reference documents the field.
- **`fence_absent` now reads as a prerequisite, not a raw reason** (tetrix-front-end#387,
  tetrix-collectors#1682). A pack card and a deferred run say the pack cannot be checked or run
  until the runner's network fence holds. On this Compose bundle that fence is the `pack-sandbox`
  network plus the egress proxy's deny list, which now names every service in `docker-compose.yml`
  instead of a short list, so an outside pack cannot reach one of them by its container address
  (tetrix-collectors#1675).

In 1.1.36 (published), which moved the collectors to `sha-fe43ac0` and the front-end to
`sha-5bf8eb4` and added two services, the pack runner pool (`tetrix-pack-runner:sha-fe43ac0`) and
its egress proxy:

- **Outside data-source packs** (collectors `sha-fe43ac0` with front-end `sha-5bf8eb4`): an admin can
  add a pack that Tetrix did not write from a registry address, under Sources > Manage sources, after
  a sideload warning, and later update or remove it. Every surface that shows its source marks it as
  an outside pack (tetrix-collectors#1673, tetrix-front-end#385).
- **Two new services.** `collectors-pack-runner` (two replicas) is the only place an outside pack's
  code runs. It has no secret, no volume and no route out: it sits only on `pack-sandbox`, a new
  internal Docker network. `collectors-pack-egress` runs the collectors image and is a runner's only
  way out, through a `CONNECT` proxy that checks each tunnel with `collectors-api` and refuses the
  bundle's own services. `collectors-api`, `collectors-worker` and `collectors-healthcheck` join
  `pack-sandbox` to reach the runners. A runner's DNS points at 127.0.0.1, so it resolves no name
  of its own.
- **Migrations** (run by `collectors-migrate`, additive, no backfill): `0050_source_pack_record`,
  `0051_pack_leases` and `0052_sandbox_refusal_counts`. Downgrading below `0050` refuses while an
  outside pack exists, and below `0051` while a webhook delivery is still pending.
- **New env:** none to set. `PACK_RUNNER_IMAGE_TAG` pins the runner like the other image tags. In
  `customer_mirror` mode (`TETRIX_REGISTRY_MODE`) the collectors read outside packs only from the
  mirror in `TETRIX_IMAGE_ORIGIN`; set both together. The baked `tetrix index` CLI stays `cli-v0.6.8`.

In 1.1.35 (published), which moved the collectors to `sha-89ea7fa` and the front-end to
`sha-339f465`, the data-source packs release-one close-out:

- **Collectors `sha-89ea7fa`:** a config-only edit that switches a connection's auth mode runs that
  mode's credential check (tetrix-collectors#1540). A webhook delivery for a connection whose pack is
  not loaded gets a 503 and the binding shows as degraded (#1541). Disconnecting a source deletes the
  webhook Tetrix registered on it (#1543). The image keeps only the Google discovery documents the
  packs use, about 110 MB smaller. The baked `tetrix index` CLI stays `cli-v0.6.8`. No migration, no
  new env.
- **Front-end `sha-339f465`:** blanking an optional field while editing a source clears it
  (tetrix-front-end#377), and the AWS External ID step validates the connection before it finishes
  (#379). Needs collectors `sha-89ea7fa` or newer.

In 1.1.34 (published), which moved the collectors to `sha-52b0d41`:

- **Collectors `sha-52b0d41`:** the baked `tetrix index` CLI is `cli-v0.6.8`. In a Vue or Svelte
  file, a `<script>` inside an attribute value no longer swallows or cuts the script block
  (tetrix-ee#259). A GitLab repo that the ingestion budget cut keeps its "raise the budget?"
  question even when the sync that cut it dies before asking: the next sync asks, once
  (tetrix-collectors#1549). No migration, no new env.

In 1.1.33 (published), which moved the collectors to `sha-41aaa36` and the daemon/remote to
`sha-fbd9dbe`:

- **Collectors `sha-41aaa36`:** the baked `tetrix index` CLI is `cli-v0.6.7`, which 1.1.32 meant to
  ship. It writes its coupling sidecars with `skipEmbedding`, so they are keyword-indexed and get no
  vector. The code is the same as `sha-fea66c8` plus a test-only fix. No migration, no new env.
- **Daemon/remote `sha-fbd9dbe`:** only the indexer's Vue/Svelte parser changes (tetrix-ee#259). No
  store migration, no new env.

In 1.1.32 (published), which moved the collectors to `sha-fea66c8`, the front-end to `sha-ce77f19`
and the daemon/remote to `sha-6f0578c`:

- **Data-source packs** (collectors `sha-fea66c8` with front-end `sha-ce77f19`): each source type
  (GitHub, AWS, Kubernetes, and so on) belongs to a pack. An admin can turn a pack off under Sources >
  Manage sources, which removes its sources from Add source. Every built-in pack is on after the
  upgrade, so nothing changes until an admin turns one off. Add source now builds its form, field
  help and pickers from the collectors catalog. **Migration `0049_source_packs`** (one new table,
  no backfill) runs in the migrate step. No new required env. The front-end needs this collectors
  build or newer; keep the two pins together.

- **Daemon/remote `sha-6f0578c`:** `INDEX` and `INDEX_BATCH` accept an optional per-item
  `skipEmbedding` (tetrix-ee#264): the row is keyword-indexed and gets no vector. A client that does
  not send it sees no change. No store migration, no new env.

- **Collectors `sha-fea66c8`** also carries everything in `sha-948ecb6`. Its baked `tetrix index` CLI
  is `cli-v0.6.6`, not `cli-v0.6.7` as first stated; 1.1.33 ships `cli-v0.6.7`:
  - **Code index, two repos at once:** a sync that re-indexes several repos now indexes two at a
    time by default, each on its own daemon connection. On a test install this ended indexing about
    20-30% sooner with peak memory unchanged.
  - **If a collectors container runs out of memory or disk after the upgrade** (two large repos
    indexed at once), set `CODE_INDEX_INDEX_CONCURRENCY=1` in `.env` and run
    `docker compose up -d` to go back to one at a time. On Helm (chart 1.1.32) the same setting is
    `collectors.worker.indexConcurrency: "1"`.

In 1.1.31 (published), which moved the collectors to `sha-975a9f6`, the daemon/remote to
`sha-f3f773c` (tetrix-ee main `f3f773c`) and the gateway to `sha-0d55284`:

- **Collectors `sha-975a9f6`:**
  - **MCP org isolation:** on a multi-tenant install, an organization with no synced connection gets
    "no graph for this organization" instead of reads across every organization, and a by-id read of
    another organization's entity reads as not found.
  - **Findings API:** findings can be acknowledged, marked expected, resolved and reopened.
  - **Code index:** covers build/config, schema, web and docs files (secrets and data stay out),
    gates file rows on a content hash, and indexes repos in parallel. A dead daemon connection
    raises instead of dropping rows. The baked CLI is `cli-v0.6.6`.
  - **Diagnostics:** they read the daemon's Meilisearch task queue (a backlog is raised as
    `keyword_backlog`).
  - **Kubernetes:** all-namespace lists are paged.
  - **Meilisearch:** a pending-task timeout is retried on single writes too.
  - **GCP:** a finding for IAM grants to deleted principals.
  - **AWS:** every region is read.
  - **CronJobs:** a failed run is no longer reported as a crash loop.
  - **Kafka:** the prefix-deny fix 1.1.30 held back.
  - **Native indexer:** the collector-side attribution path is retired, so
    `CODE_NATIVE_SELF_ATTRIBUTE=0` is ignored and logged once.
  - **Coupling sidecars:** `tetrix index` is the only writer of the import/inheritance/type
    sidecars, so each edge has one id form. `CODE_NATIVE_EMIT_COUPLING_META=0` is now ignored and
    logged once. A one-time, automatic step deletes the old collector-written duplicates; it shows
    on the run row as `coupling_dedupe_deleted` / `coupling_dedupe_kept`. The first sync after the
    upgrade reads every indexed repo's symbols once for it (about 12 extra minutes for 14 repos);
    later syncs re-check only repos that still have kept rows.
  - **No migration** (the schema stays at `0048_findings_members_gin`). No new required env.
- **Daemon/remote `sha-f3f773c`:** `METRICS` reports the Meilisearch task queue and index numbers in
  an optional `backends` block (tetrix-ee#249), and the `tetrix index` CLI work since then. No store
  migration, no new env.
- **Gateway `sha-0d55284`:** the same source rebuilt (only CI changed, gateway#53).

In 1.1.30 (published):

- **Collectors `sha-7055373`:** the MCP snapshot tools say why a graph is missing (an organization
  with no connections, a build in progress, or a build that failed) instead of advising a sync, and
  queue one build when that helps. Also per-owner fair dequeue, faster MCP traversals, large-repo
  code indexing fixes, KMS key versions with an idle-key finding, test-to-code `covers` edges and
  Kafka topics. **Migrations `0047_finding_result_watermark` and `0048_findings_members_gin`**
  (additive, run by the migrate job). No new required env. `CODE_NATIVE_SELF_ATTRIBUTE` now
  defaults to `1`.
- **Daemon/remote `sha-d64b4c9`** (tetrix-ee#231): the native indexer resolves Rust `use` paths, so
  Rust imports become edges. No store migration, no new env.
- **Front-end `sha-1036d52`** (tetrix-front-end#355): a scaled-down workload reads "scaled down from
  N" from its expected replicas. Without those fields the wording is unchanged.

1.1.29 (never published on its own) moved the collectors to `sha-ba4a0b0` and Keycloak to 26.8.1
(`sha-04b1e55`):

- **Reliability:** the saga's stop check is bounded and fails open; persist re-sends a write the
  daemon marked retryable instead of failing the run; a drained run records why it was drained
  (pod, build, signal) and the next worker names the cause.
- **Visibility:** `connection_health` flags a source whose lifecycle read keeps timing out,
  `graph_summary` shows each running source's current step and progress, and the graph
  diagnostics report the snapshot's shard store and its refused whole reads.
- **Correctness:** retired entities no longer block or create edges in three resolvers;
  PagerDuty, incident.io, Vercel, Supabase, vSphere and GitLab no longer retire or erase data on a
  partial or failed read.
- **Security:** `save_session` refuses credential-shaped text in anything it shares with the org.
- **Migration `0046_whole_read_refusals`** (collectors): two nullable columns, no backfill. No new
  required env.

Keycloak `sha-7f0c138` → **`sha-04b1e55`** (26.7.3 → 26.8.1, tetrix-iam#64): the upstream DCR
scope fix (keycloak#50807; the SPI and the DCR repair loop stay, because requested write scopes are
still born optional) and the 26.7.4 to 26.8.1 security fixes. **Before you upgrade a Compose install
from 26.7.x:**

- **Dump the keycloak database.** The first start migrates it forward only, and a 26.7.3 server on
  a migrated database answers every identity-provider query with HTTP 500. `docker compose up` does
  not roll back, so keep a dump you can restore:
  `docker compose exec -T postgres pg_dump -U postgres -Fc keycloak > keycloak-before-26.8.1.dump`
  (the Helm chart makes this copy automatically).
- **Send a test email** (System → Email → Send test email). 26.8.1 refuses to send when StartTLS is
  on and the mail server does not offer it; 26.7.3 sent that mail in plaintext.
- Expect a short login outage while Keycloak restarts.

Every other pin is unchanged: gateway `sha-6fd804d`, audit-logs `sha-2a150cc`, and admin-api /
licensing / updater `sha-349d602`.

Earlier, 1.1.28 moved only the front-end, to `sha-8161019`: tetrix-front-end#346 (customer Platform update card for
owners/admins, support-only Observability, Settings copy, live support tickets, the overview
coverage map for every catalog connector) and #347 (support-ticket live updates). It is SPA only,
with no new env and no migration. 1.1.27's pins, unchanged then except the front-end:
daemon/remote `sha-89456c6`, collectors `sha-0c3bce5`, front-end `sha-8161019`,
gateway `sha-6fd804d`, iam `sha-7f0c138`, audit-logs `sha-2a150cc`, and
admin-api / licensing / updater `sha-349d602`. 1.1.27 unfreezes the graph snapshot on large
graphs. It also includes the Keycloak provisioning fixes that were numbered 1.1.26 and never
published on their own:

- **Collectors `sha-0c3bce5`** (the 1.1.26 collectors bundle, tetrix-collectors#1383, and the rest
  of `60087ad..763739e`):
  - the exported graph drops every edge whose endpoint is stale (#1368);
  - a build too large for one snapshot row is published as streamed shard rows instead of being
    refused, so a large graph's snapshot stops freezing (ADR-0111 9b-lite, #1346, #1360);
  - Explore reads the slim projection, so it works on those large builds too (#1379);
  - lifecycle bookkeeping, the GHE code index and writer batching fixes (#1365, #1364, #1363).
- **Migrations `0044_graph_snapshot_shards` and `0045_graph_snapshot_shards_vacuum`**
  (collectors): new tables and their autovacuum settings, no backfill. Nothing adds a required env
  var: `SNAPSHOT_SHARD_ABOVE_BYTES`, `SNAPSHOT_BUILD_MODE` and `READ_MODEL_BLOB_WRITE` are optional.
- **Daemon/remote `sha-89456c6` and gateway `sha-6fd804d`**: rebuilds of the same source (only CI
  changed: tetrix-ee#223, gateway#52).
- **Keycloak provisioning** (`chart-scripts/`, from Helm 1.1.26 and 1.1.27): the anonymous DCR
  allowed-scopes policy is written after the scopes it names exist, so a fresh install's first
  provisioning run no longer leaves MCP clients with HTTP 403. The anonymous client limit is
  managed (default 500), and a failed policy write is reported as `DCR-POLICY-FAILED`. The repair
  job can delete idle anonymous DCR clients (on by default: it stamps first, and deletes only after
  30 days idle).
- **Keycloak stayed on `sha-7f0c138`** (26.7.3) in 1.1.27; 26.8.1 arrives in 1.1.29.
- Front-end, audit-logs and the admin-api trio are unchanged.

From 1.1.25: the collectors migrate job applies `0044_graph_snapshot_shards` and
`0045_graph_snapshot_shards_vacuum`; no new required env.

Earlier, 1.1.25 moved the collectors to `sha-60087ad` (a large graph's snapshot stops exporting
`_search_text` and a refused rebuild is recorded and backed off; tetrix-collectors#1345, #1336,
#1338, #1337, #1349, with migration `0043_graph_snapshot_refusals`), the admin-api trio to
`sha-349d602` (tetrix-admin-api#196) and the front-end to `sha-fb128fa` (tetrix-front-end#342).

Earlier, 1.1.24 moved the admin-api trio to `sha-4658be2` (the updater dry-runs every object
through the cluster's admission policies before an update or a Recover, a release whose rollback a
policy refuses can be recovered by upgrading forward, and the updater checks its own account's
permissions; tetrix-admin-api#189–#194), the front-end to `sha-c2f1e10` (the Platform card shows
the release history, the stuck-release error, the admission check and the roll-forward recovery;
tetrix-front-end#333–#337) and the collectors to `sha-61ad14a` (the admin-only MCP triage reports
updates blocked by admission and the updater's readiness; tetrix-collectors#1318, #1319).

Earlier, 1.1.23 moved the collectors to `sha-19e9c7b` (the correlation read leaves `_raw` in
the daemon, collectors#1313; the admin-only `diagnostics_platform` MCP tool, #1315) and the
admin-api trio to `sha-5ea730e` (a failed in-app upgrade reports Helm's `Error:` line first,
admin-api#186). It also added the optional `PLATFORM_DIAGNOSTICS_TOKEN`, passed to admin-api and
collectors-mcp so the MCP can read the updater's evidence.

Earlier, 1.1.22 moved the collectors to `sha-3319b28` (a stale queue claim no longer
crash-loops the worker; the graph snapshot is built a page at a time) and the daemon/remote to
`sha-624356d` (the native code index `INDEX_BATCH` uses canonical entity ids).

Coming from 1.1.16 instead, the stack also applies
daemon migration `021_tetrix_support_role`, collectors `0042_inbox_processed_at` and
licensing `0004_inspection_window` on the next `up` (those came in 1.1.21). 1.1.21 added the
Tetrix support account (the `tetrix_support` role: an org admin for access, no seat; it
signs in to its org without two-factor sign-in). Only addresses in
`TETRIX_ADMIN_API_SUPPORT_EMAIL_DOMAINS` (optional, default `deskree.com`) or the
inspection's support email can hold it. The collectors worker has an opt-in run
executor (`WORKER_RUN_EXECUTOR`, default `inline`; see `.env.example`), and the Keycloak
provisioning scripts in `chart-scripts/` add the entitled `collector:admin` mapper on
the MCP scopes (`res:mcp`, `graph:read`) as well as `res:api`.

Cloud first-provision (`release_catalog`) may only approve a version that exists
as a **published GitHub Release in this repository**. Helm chart tags this repo
has not released (for example helm `v0.8.54`) are not catalog rows. Approval
lives in **Deskree Ops**: auto-approve (`/api/cron/approve-public-install`) or
Support › Releases › Approve. This public repo has no ingest/finalize secrets
and does not call helm `OPS_RELEASE_FINALIZE_TOKEN`. Cutting a new public tag
+ Release is what makes a new lock eligible.

---

## Before you start

| Need | Notes |
|------|-------|
| A Deskree **license token** | Required to pull images from `registry.deskree.com`. Ask your Deskree representative. |
| `OPENAI_API_KEY` | Used for embeddings / semantic search. Compose prompts for it; Helm can set it later in the SPA. |
| Network to `ops.deskree.com` | License verify keys and the short-lived registry credential are minted here. |

Images tagged `deskree/*` pull through **`registry.deskree.com`**, Deskree's
pull-through proxy. The credential is minted from your `LICENSE_TOKEN` and is
valid for **at most an hour**. Third-party images (PostgreSQL/pgvector, Neo4j,
Meilisearch, SeaweedFS, OpenBao) keep their own public origins.

To evaluate **without** a license token, pull first-party images from Docker Hub
instead (see each path below).

---

## Kubernetes — Helm (production)

The chart is an **OCI artifact**. Install it with Helm — do not clone a chart
source tree.

Requires Helm 3.8+, Kubernetes 1.23+, a StorageClass, a public DNS record, and
TLS (cert-manager ClusterIssuer **or** a pre-created TLS secret).

```bash
helm upgrade --install tetrix \
  oci://registry-1.docker.io/deskree/tetrixaidb-chart \
  --version 1.1.42 \
  --namespace tetrix --create-namespace \
  --timeout 25m --wait=false \
  --set ingress.host=tetrix.yourcompany.com \
  --set ingress.tls.certManager.clusterIssuer=letsencrypt-prod \
  --set-file secrets.licenseToken=./license.jwt
```

Do **not** pass `--wait` or `--atomic` on a default install. Post-install hooks
(schema, Keycloak, OpenBao) run after the main workloads; `--wait` blocks on
collectors becoming Ready before those hooks finish. Watch Jobs with
`kubectl -n tetrix get jobs`.

A starter values file is in [`helm/values-example.yaml`](helm/values-example.yaml).
A commented customer-safe skeleton is [`helm/values-reference.yaml`](helm/values-reference.yaml).
The curated parameter catalog (every typical key, Table 1.8-G secret keys, unlicensed
path, external DBs, opt-in collectors) is **[`HELM.md`](HELM.md)**.
You can also `helm show values oci://registry-1.docker.io/deskree/tetrixaidb-chart --version 1.1.42`
for the machine-readable full catalog.

**Without a license token** (Docker Hub / air-gapped / your own mirror).
First-party `deskree/*` images on Docker Hub are **private** — create a pull
secret first or pods stay in `ImagePullBackOff`:

```bash
helm upgrade --install tetrix \
  oci://registry-1.docker.io/deskree/tetrixaidb-chart --version 1.1.42 \
  --namespace tetrix --create-namespace \
  --timeout 25m --wait=false \
  --set ingress.host=tetrix.yourcompany.com \
  --set ingress.tls.certManager.clusterIssuer=letsencrypt-prod \
  --set global.imageOrigin="" \
  --set adminApi.updater.registryBroker.enabled=false \
  --set 'global.imagePullSecrets[0].name=your-dockerhub-secret'
```

Passwords auto-generate on first install and are reused on upgrade. Pin any
secret explicitly with `--set secrets.<name>=…` if you need to.

---

## Docker Compose — evaluation and single-host

Requires Docker + Compose v2.24+, `openssl`, `curl`, `python3` and `envsubst`.
`envsubst` comes from GNU gettext and is not on a stock macOS: `brew install gettext`
(Debian/Ubuntu: `apt-get install gettext-base`). `setup.sh` stops with this hint
if it is missing.

### 1 — Get these files

**Newest release:** `--latest` installs the newest published release of this
repository. The command doesn't change from release to release:

```bash
curl -fsSL https://raw.githubusercontent.com/deskree-inc/tetrix-install/main/scripts/download.sh \
  | bash -s -- --latest ~/tetrix-docker
cd ~/tetrix-docker
```

It reads `version` and `bundle_sha256` from that release's `public-release.json`,
prints the version it resolved, then downloads and verifies the bundle exactly as
`--version` does. It stops without downloading the bundle if that file can't be
fetched or doesn't hold a valid version and checksum. The checksum comes from the
**same** GitHub release as the bundle, so it catches a broken or truncated
download, not a tampered release.

**Pinned version (stricter):** pass the exact version and a SHA-256 you took from
the release page or from Deskree. It is the `bundle_sha256` field of the release's
`public-release.json` asset. This example pins 1.1.41 from the
[v1.1.41 Release](https://github.com/deskree-inc/tetrix-install/releases/tag/v1.1.41). To pin a
later release, take both values from that release's `public-release.json`:

```bash
curl -fsSL https://raw.githubusercontent.com/deskree-inc/tetrix-install/main/scripts/download.sh \
  | bash -s -- --version 1.1.41 --sha256 4e41adee9ac8b3498786792b0ae192e64531231a8a8472f2973404eb6fb01b83 ~/tetrix-docker
cd ~/tetrix-docker
```

In this mode `download.sh` refuses to run unless it gets **both** `--version` and
`--sha256`. It verifies the checksum before extracting anything. `--latest` cannot
be combined with `--version`, `--sha256` or `--dev-main`.

Already cloned this repo? `cd` into it — the repository root **is** the compose
bundle.

<details>
<summary><strong>Development only:</strong> track the default branch</summary>

`--dev-main` copies this repository's `main` branch. It is **unversioned** — no
release, no checksum — so use it only while developing *on* this bundle, never
for a deployment you have to support:

```bash
curl -fsSL https://raw.githubusercontent.com/deskree-inc/tetrix-install/main/scripts/download.sh \
  | bash -s -- --dev-main ~/tetrix-docker
```

`--dev-main` cannot be combined with `--version` / `--sha256` or `--latest`.

</details>

### 2 — Run setup

```bash
chmod +x scripts/setup.sh
./scripts/setup.sh
```

Put your Deskree license token in `.env` as `LICENSE_TOKEN=…` **before** setup
(or the `deskree/*` image pulls will fail). The script will:

- Create `.env` from `.env.example` if missing
- **Prompt only for `OPENAI_API_KEY`** (or `export OPENAI_API_KEY=sk-...` first)
- Auto-generate unset passwords / Keycloak secrets into `.env`
- Generate TLS certs and Traefik routes
- Add `tetrix.local` to `/etc/hosts` (sudo prompt)
- Fetch Deskree license verify keys
- Mint the `registry.deskree.com` credential and run `docker compose up -d`

Wait 3–6 minutes, then open **https://tetrix.local/**. If setup ends with `Install FAILED`
instead, read the error above it. An image pull that failed with `EOF` or a timeout only needs
`./scripts/setup.sh` to be run again: it reuses everything it generated.

**One install per project name.** The compose project is named `tetrix`, which also names the
volumes (`tetrix_postgres-data`, …). A second install on the same Docker host needs its own
`COMPOSE_PROJECT_NAME` in `.env` before its first setup, or it would share the first install's
data. `setup.sh` refuses a new install that finds another install's volumes and says how to
proceed.

| What | URL |
|------|-----|
| Web UI | https://tetrix.local/ |
| Sign-in (Keycloak) | https://tetrix.local/auth |
| Collectors API | https://tetrix.local/api/v1 |
| MCP | https://tetrix.local/mcp |
| Daemon (CLI/SDK) | tcp://localhost:7779 |

**SPA login:** `KEYCLOAK_OWNER_EMAIL` / `KEYCLOAK_OWNER_PASSWORD` in `.env`
**Daemon SDK:** `AIDB_USERNAME` / `AIDB_PASSWORD` in `.env`

Accept the self-signed certificate in your browser on first visit.

**Bootstrap only (no start):** `./scripts/setup.sh --no-start`

Every first-party image is multi-arch (`linux/amd64` + `linux/arm64`) and the
compose file pins no platform, so Docker runs the host's native variant on Apple
Silicon and Intel/AMD64 alike. To force a platform (emulation), add a `platform:`
key for that service in `docker-compose.override.yml`.

**Pulling from Docker Hub instead** — set `TETRIX_IMAGE_ORIGIN=` and
`TETRIX_BROKER_ENABLED=false` in `.env`, then use your own `docker login` if
needed.

---

## Day-to-day (Compose)

```bash
docker compose logs -f keycloak daemon remote frontend collectors-api
docker compose down                  # stop (keeps data)
docker compose down -v               # stop + wipe data
```

Registry credentials expire within the hour. Before a later `docker compose pull`:

```bash
./scripts/registry-login.sh
```

On a long-lived host, install a 30-minute refresh:

```bash
./scripts/install-credential-timer.sh
```

Full reset:

```bash
docker compose down -v
rm -rf runtime/* certs/*
./scripts/setup.sh
```

---

## Upgrades (Compose)

**In-app (Owner):** Settings → System → Platform, after enabling the opt-in
`updater` compose profile:

```bash
docker compose --profile updater up -d updater
```

**Manual:** download the next `deploy-docker-<version>.tgz` from this repo's
[Releases](https://github.com/deskree-inc/tetrix-install/releases), then:

```bash
cd ~/tetrix-docker
cp .env .env.backup
tar -xzf deploy-docker-<version>.tgz --strip-components=1
./scripts/setup.sh --no-start
./scripts/registry-login.sh
docker compose pull
docker compose up -d --remove-orphans
```

`setup.sh` never rotates existing secrets and never overwrites a non-empty pin.

**Collectors `sha-1361407` is a one-way schema advance from anything older than `sha-fea66c8`.** The
migrate job runs `alembic upgrade head`. `sha-1361407` adds no migration of its own; the schema stays at `0052_sandbox_refusal_counts`. `sha-fe43ac0` adds `0050_source_pack_record`, `0051_pack_leases` and `0052_sandbox_refusal_counts` (additive, no backfill). `sha-89ea7fa`, `sha-52b0d41` and `sha-41aaa36` add no migration of their own. `sha-fea66c8` adds `0049_source_packs` (one new table, no backfill). `sha-948ecb6`, `sha-975a9f6`, `sha-9058736` and `sha-2c700ce` add no migration of their own. `sha-7055373` adds `0047_finding_result_watermark` and
`0048_findings_members_gin` (additive, no backfill). `sha-ba4a0b0` added `0046_whole_read_refusals` (two nullable columns on
`graph_snapshots`, no backfill). `sha-0c3bce5` added `0044_graph_snapshot_shards` and
`0045_graph_snapshot_shards_vacuum` (new tables and their autovacuum settings, no backfill).
`sha-60087ad` added `0043_graph_snapshot_refusals` (a new empty table, no backfill); `sha-61ad14a`, `sha-19e9c7b`, `sha-3319b28` and `sha-6e4d334` add no migration of their own.
From `sha-6e4d334` / `sha-1723847` that applies `0042_inbox_processed_at` and then `0043_graph_snapshot_refusals`.
`0042_inbox_processed_at` is one plain index on `inbox.processed_at`, no backfill. From `sha-f3ac783` / `sha-8b8037f` that applies
`0040_observability_failure_acks` and `0041_observability_indexes` (an additive table and
indexes, no backfill). From `sha-8b8037f` / `sha-d43cbb8` that applies `0038_infra_event_dedupe`
and `0039_resource_samples` (additive tables, no backfill). From `sha-a21e125` that applies `0037_snapshot_build_started`
(additive nullable `graph_snapshots.build_started_at`, no backfill). From `sha-a6affe4`
that applies `0033_graph_snapshot_stale`, `0034_runs_read_indexes`,
`0035_graph_snapshot_content_sha` and `0036_run_loop_ticked_at` (additive nullable
columns and indexes, no backfill). An install older than `sha-d8aa8ee` also applies
`0032_checkpoint_digest`. An install older than `sha-74a4d83` also applies
`0030_redact_git_tokens` (it rewrites GitHub tokens already stored in the run ledger; the
downgrade is a no-op, and any token it redacts was already readable and must be rotated)
and `0031_findings` (additive tables). After that, `alembic_version` is
`0046_whole_read_refusals`. Restoring an older collectors pin and running
`docker compose up -d` does not bring collectors back: that image does not know the new
revision, the migrate command exits, and every collectors service waits on it. Put
`sha-ba4a0b0` back, or restore the `control_plane` database. The only signal that 0030
scrubbed anything is a count line on that one-shot's stdout.

**Identity salt (`TETRIX_IDENTITY_SALT`).** Every collectors service reads the
same one from `.env` (empty by default = unsalted, as every compose install has
run so far). Leave it empty on an existing install that holds admin-mapped
emails: setting it re-keys every stored email hash (the hash is one-way, so
those mappings must be re-entered). For a **new** install, set it once
(`openssl rand -hex 32`) before the first `up`.

**Keeping this compose in step with the Helm chart.** This `docker-compose.yml`
is maintained by hand next to the chart's own Compose twin. For the collectors
platform-health and identity keys (`TETRIX_MCP_API_BASE_URL`,
`TETRIX_API_SERVICE_READYZ_URLS`, `TETRIX_MCP_API_TIMEOUT_S`,
`TETRIX_IDENTITY_SALT`) CI fails when the two drift:
`scripts/assert-chart-compose-collectors-env.sh` compares them with the chart
values recorded in `scripts/chart-compose-collectors-env.lock.json`. After
mirroring a chart change, refresh the lock with
`scripts/assert-chart-compose-collectors-env.sh --chart-ref vX.Y.Z --update-lock`
(needs read access to the chart repository).

---

## Troubleshooting

| Problem | Fix |
|---------|-----|
| `pull access denied` / `unauthorized` for `deskree/*` | Credential expired (≤ 1 h). `./scripts/registry-login.sh`, then retry. Install `./scripts/install-credential-timer.sh` on long-lived hosts. |
| No licence, or air-gapped host | Set `TETRIX_IMAGE_ORIGIN=` and `TETRIX_BROKER_ENABLED=false` in `.env` |
| Blank UI / crypto errors | Re-run `./scripts/setup.sh` (fixes `/etc/hosts` + certs) |
| `REFUSING TO START: Docker volumes for the compose project 'tetrix' already exist` | Another install's data is on this host and this `.env` is new. Set `COMPOSE_PROJECT_NAME` in `.env` for a separate install, or copy that install's `.env` here. Never `docker compose down -v` here to get past it: that deletes the other install's data. |
| `Install FAILED: 'docker compose up -d' exited … before it started anything` | Usually an image pull. `EOF`, timeout or reset: re-run `./scripts/setup.sh`. `unauthorized`: `./scripts/registry-login.sh`, then re-run. |
| `Get "https://registry.deskree.com/token?…": EOF` on image pulls (often several at once) | The registry login request was too large for a network that drops big first packets (broken path-MTU discovery). Fixed on Deskree's side on 2026-12-10: credentials issued since then are about half the size. Run `./scripts/registry-login.sh` to get a fresh one, then re-run `./scripts/setup.sh`. On Helm, the credential refresh replaces it within the hour. If it still fails with a fresh credential, ask your network team to check MTU / MSS clamping on the path to `registry.deskree.com`. |
| `password authentication failed` | This `.env` does not match the volumes' passwords. If the volumes are another install's, see the `REFUSING TO START` row. If they are this install's and you do not need the data: `docker compose down -v`, then `./scripts/setup.sh` |
| Keycloak not ready | `docker compose logs keycloak keycloak-provision` |
| Collectors worker / OpenBao | `docker compose logs vault-init vault-unseal collectors-worker` |
| License paste fails with `unknown_kid` | Re-run `./scripts/setup.sh`, recreate `licensing`, then re-paste |
| Setup fails fetching ops keys | Need network to `ops.deskree.com` |
| `exec format error` / `Exited (255)` on frontend or collectors-* | Bundles up to 0.9.0 pinned those services to `linux/arm64`; on an x86-64 host without QEMU binfmt they cannot start. Upgrade the bundle — nothing to set in `.env` (stale `FRONTEND_PLATFORM`/`COLLECTORS_PLATFORM` lines are ignored). |
| `unknown flag: --quiet` / `docker compose` not a command | Install Compose v2 (`docker-compose-v2` on Ubuntu). `setup.sh` installs the plugin when `apt-get` is present. Do not pass `--quiet` to `docker compose pull`. |

Paste a real Deskree-issued license token in the SPA after sign-in (or set
`LICENSE_TOKEN` in `.env` and recreate `licensing`).
