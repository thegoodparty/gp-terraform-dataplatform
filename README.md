# Good Party Data Platform

Terraform configuration for managing the Good Party data infrastructure:
- **Databricks Unity Catalog** - Mart schemas and access control
- **Astronomer (Astro)** - Airflow deployments for orchestration

## Quick Start

### Prerequisites

- Terraform ~> 1.14.4 (`brew install hashicorp/tap/terraform`)
- Astro CLI (`brew install astronomer/tap/astro`)
- Databricks CLI with `DEFAULT` and `ACCOUNT` profiles configured

### Setup

1. Copy configuration files:
   ```bash
   cp .env.example .env
   cp terraform.tfvars.example terraform.tfvars
   ```

2. Fill in your values in both files

3. Load environment variables:
   ```bash
   source .env
   ```

4. Initialize Terraform:
   ```bash
   terraform init
   ```

5. Import existing resources (first time only):
   ```bash
   # Databricks catalog
   terraform import databricks_catalog.main goodparty_data_catalog

   # Astro workspace
   terraform import astro_workspace.data_engineering <workspace-id>
   ```

6. Apply:
   ```bash
   terraform plan
   terraform apply
   ```

---

## Databricks Unity Catalog

### What It Manages

- Catalogs: `goodparty_data_catalog` (everything dbt builds), `raw` (loader
  output), `dev` (personal and CI work), and `segment_storage`
- Mart schemas with automatic reader groups and permissions
- Service principal access (dbt Cloud, Airbyte, etc.)

### The raw and dev catalogs

`raw` holds what the loaders write: Airbyte's streams, the L2 voter files, and
the sources the pipelines produce. It is a separate catalog because `analyst`
holds `SELECT` across all of `goodparty_data_catalog` and Unity Catalog has no
`DENY`, so a raw schema inside prod would be readable by every masked reader.
Someone who needs raw in the clear reads it as `pii_viewer`, `transformer` or
`admin`.

Raw tables carry tags, and `policies_raw_dev.tf` attaches the two column masks
to raw for `account users`, excepting `pii_viewer` (and the `transformer` nested
in it) and the loaders, which must merge on clear keys. Unlike prod, raw and
dev do not except `data-engineers`: an engineer elevates to `pii_viewer` to
read them in the clear. Unity Catalog evaluates the policy on the table underneath a view, so a
prod view over a raw table is masked for analyst by the raw policy. Raw also
carries the `closed_until_classified` row filter: the prod dbt hook classifies
every table the sources declare, so a raw table a loader drops and recreates
stays empty for masked readers until the next prod build re-tags it. The row
filter alone also excepts `ingest_observer`, because its CDC event logs
(`raw.gp_api.gp_api_cdc_event_log` and the dev one) are not dbt sources and must
stay readable by Grafana. That role holds SELECT on nothing else in raw, and
stays subject to the column masks.

Each raw source has one writer. `raw_sources.tf` gives every source a role,
`<source>_ingestor`, that owns `raw.<source>`, and a service principal,
`sp_<source>_loader`, that is the role's only direct member and the identity the
loading job runs as. The role holds `USE_CATALOG` on raw and nothing more, so it
reaches no other source's schema, and the `admin` role is nested in it, so fixing
or reloading a source goes through `admin`. Adding a source is an entry in `local.raw_sources`; the
loader's OAuth secret is minted by hand in the account console, never in
Terraform. `amplitude` and `hubspot` are the first two, and their Lakeflow pipelines
and the jobs that start them (`hubspot_lakeflow.tf`, `amplitude.tf`) run as
`sp_hubspot_loader` and `sp_amplitude_loader`, and belong to `github-action`. gp-api is two
sources, `gp_api_dev` and `gp_api`, one per environment. Sources not yet moved
still load as `ingestor`, which holds `CREATE_SCHEMA` on raw.

The metastore's grants are authoritative (`permissions.tf`). Attaching a new
workspace gives its `_workspace_admins_*` group metastore grants, and the next
apply revokes them unless that group is added to `local.metastore_grants` first.

`dev` holds a personal schema per user and a `ci_<pr>` schema per pull request,
the latter created by dbt Cloud. dev carries both masks and the
`closed_until_classified` row filter for `account users`, excepting only
`pii_viewer`, so a tagged table built or copied there is masked the same way. A
dev table with no lineage, such as an uploaded CSV, stays empty until its
schema owner tags it `classified`. Elevated work goes in a `pii_<user>`
schema that only `pii_viewer` can read.

Both catalogs' grants are listed in one table each in `permissions.tf` rather
than as individual blocks, so who reaches raw is a list a reviewer can read.
`tests/catalogs.tftest.hcl` asserts the shape of both: `analyst` holds nothing
on raw, the general reader groups hold nothing on raw, and the roles that build
can create the schemas they need on dev.

**One set of governance functions serves every catalog.** The raw and dev
policies use `goodparty_data_catalog.governance.pseudonym`, `redact` and
`no_rows`, the same functions as prod. A policy may use a function in another
catalog, and the reader needs no grant on that catalog: a test with
throwaway catalogs masked correctly through a view and on direct reads, for a
reader holding nothing on the function's catalog. One copy means a value
hashes alike everywhere and nothing can drift.

### Migration order

The split only works in this order, and a build that runs out of it fails rather
than doing something quiet:

1. Apply this stack. `raw` and `dev` exist, empty, and dbt reads `raw` from then
   on.
2. Copy every source schema into `raw` (same schema and table names), and copy
   the governance schema's salt row and functions. Until this lands, a build
   reads nothing.
3. The first build writes to `dev` for every non-prod target.

### Retired people groups

`data users` and `ml-users` are no longer referenced by Terraform. `staff` is the
people group now, nested in `analyst`, so its members read every mart masked: a
`mart_<name>_readers` group is how a service principal or an agent gets a
single mart, not how a person reads one. Membership on both retired groups is
assigned in the console, so removing them is a console step, not a Terraform
one:

- move anyone still in `data users` into `staff` (all 27 members are already
  there), then delete `ml-users` and `data users`;
- revoke the console-made schema-level privileges `data users` holds on `dbt`,
  `sandbox` and `analytics_dev`, which are not declared here;
- revoke the console-made volume grants on the two `sandbox` volumes
  (`user_research_uploads` and `census_acs_raw`, held by `ml-users` and
  `data users`) and on `private_nigel.object_storage`, held by `ml-users`.
  Those volumes are not declared here, so the apply leaves them alone.

The apply itself revokes the rest: the `data users` grants on `catalog_main`,
`exports_zapier_schema` and the authoritative `dbt.object_storage` and
`dbt.packages` volume grant sets, the `ml-users` grants on `model_predictions`
and `sandbox`, and the four mart reader memberships.

### Adding a New Mart

Edit `config/marts.yaml`:
```yaml
marts:
  - name: newmart
    description: "Your mart description"
```

Run:
```bash
terraform plan
terraform apply
```

This creates:
- Schema: `goodparty_data_catalog.mart_newmart`
- Group: `mart_newmart_readers`
- Grants: USE_SCHEMA, SELECT for readers; CREATE_TABLE, MODIFY for dbt_cloud

### Service principal: `product_analytics`

Read-only SP for the analytics governance loop (`omni`'s
`.github/workflows/analytics-governance.yml`). Terraform manages the principal,
its grants, and a GitHub OIDC federation policy, so the workflow authenticates
with a short-lived GitHub token and no client secret exists.

The policy trusts `repo:thegoodparty/omni:ref:refs/heads/main` with audience
`https://github.com/thegoodparty`. Adding a job-level `environment:` to that
workflow changes the token subject and breaks auth until the policy is updated.

### In-VPC jobs for Airflow

`vpc_ecs_jobs.tf` is the AWS side of gp-data-platform's `VpcEcsTaskOperator`.
Astro's workers sit outside our VPC, so a DAG step that has to reach a private
resource (today, the election database sync) runs as a Fargate task in the
gp-master-api VPC's private subnets. Airflow launches it and reads its logs.

Astro never starts a task itself. IAM has no condition key for a task's
subnets or security groups, so an identity allowed `ecs:RunTask` could attach
the other environment's security group and reach its database. Each
environment has a launcher function instead, which holds its own cluster,
network placement and base revision.

Terraform manages, per Astro environment:

- `data-platform-jobs-launcher-<env>`, the launcher function. Airflow passes
  it an image tag (the digest of gp-data-platform's `include/`), a command, non-credential environment variables and a
  `startedBy` key, and nothing else. It copies Terraform's own task definition
  revision with that image (reusing an earlier copy for the same image), and
  starts the task on its own cluster in the private subnets with its own
  environment's security group. The code is `lambdas/vpc_ecs_launcher/`, with
  tests (`python -m unittest discover -s lambdas/vpc_ecs_launcher`, needs
  boto3).
- `airflow-ecs-launcher-<env>`, which the deployment's workload identity
  assumes through the shared trust and ExternalId. It can invoke only its own
  launcher function, then describe, list and stop that cluster's tasks and
  read the job logs. It cannot run tasks, register task definitions or pass
  roles.
- `data-platform-jobs-execution-<env>`, which ECS uses to start the task. It
  can pull the image, write logs, and read two secrets: our
  `data-platform-jobs/<env>/databricks`, and gp-api's `GP_API_<ENV>`, for its
  `ELECTION_DATABASE_URL` key. IAM cannot scope a read below one secret, so
  this role can read every key of its own environment's `GP_API_<ENV>`. The
  task itself gets only that one key. There is no task role, because the
  container calls no AWS API.
- the task definition family `data-platform-jobs-<env>`, the log group
  `/ecs/data-platform-jobs-<env>`, and the secret
  `data-platform-jobs/<env>/databricks`.
- one ECR repository, `data-platform-jobs`, with immutable tags. Only untagged images expire (after a week). Tagged images are kept, because any digest may still be what an environment's deployed DAG asks for.

A bad pinned revision is never carried forward: the launcher always starts
from Terraform's revision, so a fix applied here reaches the next run.

The `vpc_ecs_jobs` output has what each Astro deployment's `vpc_ecs_config`
Variable needs.

Stays outside Terraform:

- the Databricks secret's value. It holds an Airflow connection as JSON, put
  in by hand (`aws secretsmanager put-secret-value`), with the same host,
  login, password and `http_path` as the matching Astro connection.
- the election database credential. It lives only in gp-api's `GP_API_<ENV>`,
  as `ELECTION_DATABASE_URL`, a `postgresql://` URL. Airflow reads a URL as
  a connection, so rotating it there reaches the next job run.
- the cluster, the task security group and its ingress to the election
  database: omni, `packages/gp-api/deploy/components/data-platform-jobs.ts`.
  The launcher looks up the security group by name, so omni applies first.
- the role CI pushes the image with: ops, `github-actions-data-platform-ecr-push`.

### gp-api Postgres CDC (Lakeflow Connect)

`gp_api_cdc.tf` keeps a copy of gp-api's Aurora database (`gpdb`, schema
`public`) in Databricks, a few minutes behind. One integrated CDC pipeline per
environment reads Aurora's replication slot and writes into `raw`. The Aurora
side (replication NLB, `databricks_lakeflow` role, publication and slot
script) lives in omni, under `packages/gp-api/deploy/`.

| Env  | Pipeline          | Destination schema |
| ---- | ----------------- | ------------------ |
| dev  | `gp-api-dev-cdc`  | `raw.gp_api_dev`   |
| prod | `gp-api-prod-cdc` | `raw.gp_api`       |

Each environment is its own raw source in `raw_sources.tf`. Terraform makes the
schema, owned by `gp_api_dev_ingestor` or `gp_api_ingestor`, and the pipeline
runs as that source's loader, `sp_gp_api_dev_loader` or `sp_gp_api_loader`. A
leaked dev credential therefore cannot write prod, or any other raw source. Who
reads the tables comes from raw's own grants (`pii_viewer`, `transformer` and
`dbt_cloud` read), so this file adds no readers group. The tables hold users'
personal data. Timestamps without time zone and enums arrive as strings.

Terraform manages the `gp-api-cdc-<env>` secret scopes and, per connected
env, `USE_CONNECTION` on the connection for the env's loader and
`github-action`, `READ` on the scope for the loader, and the pipeline. The
loaders need no OAuth secret, because a pipeline needs none. Failure emails go
to the data engineering alert list (`DATA_ENGINEERING_CONTACT_EMAILS`).

Stays outside Terraform, because each would put a credential in state or lives
in Postgres:

- the `databricks_lakeflow` Aurora role's password
- the `postgres-password` value in each `gp-api-cdc-<env>` scope, if
  the connection reads its password from there
- the Unity Catalog connections `gp_api_cdc_dev` and `gp_api_cdc_prod`:
  - type `postgresql`
  - host: the DNS name of the NLB `gp-api-db-<env>-replication` (omni's stack
    output `databricksReplicationHost`)
  - port 5432, database `gpdb`, user `databricks_lakeflow`
  - `trustServerCertificate` `false`, and the RDS CA bundle for us-west-2
    (https://truststore.pki.rds.amazonaws.com/us-west-2/us-west-2-bundle.pem)
    as `userProvidedServerCertificate`. Without the bundle the pipeline fails
    with "PKIX path building failed".
  - owned by `github-action`
- the `databricks_lakeflow` replication slot (omni's `create-gp-api-cdc-slot.sh`)

Order, per env, dev first:

1. **Password**: once logical replication is on, a DB admin sets the
   `databricks_lakeflow` role's password and `LOGIN`. Keep the password in
   1Password.
2. **Connection**: a Databricks admin creates `gp_api_cdc_<env>` in Catalog
   Explorer with the settings above, skips the wizard's pipeline and catalog
   steps, and sets the owner to `github-action`.
3. In one sitting, run omni's slot script, then merge a PR here adding the env
   to `gp_api_cdc_connected_envs`. Aurora keeps every change for an unread slot.

**Columns.** The publication and the Aurora role carry every column, and the
pipeline excludes none: every column of every table in `public` lands in `raw`.
Staging views decide which columns analysts see. Tag sensitive columns on the
dbt source so they are masked. A column added or dropped in gp-api triggers an
automatic full refresh of that table (`auto_full_refresh_policy`).

**Compute.** Serverless by default, set per environment in
`gp_api_cdc_serverless`. Moving an environment to classic also needs a cluster
policy (`cluster_type = dlt`, `runtime_engine = STANDARD`) on the pipeline.

### Machine actors and the roles they assume

An actor is who connects; a role is what may be done. Each machine actor has
one service principal (GitHub Actions, Airflow, Grafana and so on) in
`service_principals.tf`. A role is an account group in `roles.tf`, defined only
by its rights, with no reference to who uses it. An actor reaches a role's
rights by assuming it for a token, and holds no grants of its own.

Machine-only roles:

| Role | Rights |
|---|---|
| `ingest_observer` | Sees ingest health and no data. `CAN_VIEW` on each connected `gp-api-<env>-cdc` pipeline; `USE_CATALOG` on `raw`; `USE_SCHEMA` on each env's raw schema and `SELECT` on `raw.<schema>.gp_api_cdc_event_log` only; `CAN_USE` on the Serverless Starter warehouse |

Who may assume each role is listed next to the actor, in
`service_principals.tf` (`local.ingest_observer_assumers`), and applied through
the role's rule set in `roles.tf`. An assumer is never a member, because
membership would give a token without a role the group's rights. A new kind of
ingest pipeline grants `ingest_observer` its view rights next to the pipeline.

| Actor | Assumes |
|---|---|
| `sp_grafana` | `ingest_observer` |

The Grafana data source (Infinity, OAuth2 client credentials):

- Token URL: `https://<workspace host>/oidc/v1/token`, scope `all-apis`.
- Client ID: `sp_grafana`'s application id. Client secret: its OAuth secret.
- Endpoint parameter `assume_group`: the role's group id, from the Terraform
  output `machine_role_group_ids`.

Stays outside Terraform, because `databricks_service_principal_secret` records
the value in state: an account admin creates the OAuth M2M secret for
`sp_grafana` in the account console and stores it only in Grafana. Rotate it
there the same way.

### gp-api Postgres federation (Lakehouse Federation)

`gp_api_federation.tf` lets Databricks query gp-api's Aurora database (`gpdb`)
live, through a Unity Catalog connection and a foreign catalog. Nothing is
copied. The AWS and Postgres side (an internet-facing NLB in front of an RDS
Proxy, allowlisted to Databricks' outbound IPs, and the `databricks_federation`
role) and its runbook live in omni
(`packages/gp-api/deploy/databricks/federation/`). Serverless compute reaches
Aurora through that NLB, so nothing here configures the network.

| Env  | Foreign catalog | Connection    | Secret scope             | Readers group           |
| ---- | --------------- | ------------- | ------------------------ | ----------------------- |
| dev  | `gp_api_pg_dev` | `gp_api_dev`  | `gp-api-federation-dev`  | `gp_api_pg_dev_readers` |
| prod | `gp_api_pg`     | `gp_api_prod` | `gp-api-federation-prod` | `gp_api_pg_readers`     |

The catalogs expose users' personal data. The readers groups start empty; add
members in the console. The `gp_api`
and `dbt_cloud` service principals read both catalogs.

Terraform always manages the secret scopes and the readers groups. For each env
in `gp_api_federation_envs` (`dev` and `prod` by default) it also manages:

- the foreign catalog over database `gpdb`, using connection `gp_api_<env>`
- `USE_CATALOG`, `USE_SCHEMA` and `SELECT` on the catalog for the readers
  group, `gp_api` and `dbt_cloud`
- `USE_CONNECTION` and `CREATE_FOREIGN_CATALOG` on the connection for
  `github-action`, which creates the catalog. Readers need no connection grant
  to query on serverless or standard compute.

Stays outside Terraform, because each would put a credential in state or lives
in Postgres:

- the `databricks_federation` Postgres role's password (and `LOGIN`)
- the `postgres-password` value in each `gp-api-federation-<env>` scope, if
  the connection reads its password from there
- the Unity Catalog connections `gp_api_dev` and `gp_api_prod` (type
  `postgresql`, host = the NLB's DNS name from omni's stack output
  `databricksFederationHost`, port 5432, user `databricks_federation`,
  `sslmode` `verify-ca`, the Amazon root CAs), owned by `github-action`

Order. Steps 1 to 4 for both envs, then one Deploy:

1. **omni deploy** creates the env's NLB and RDS Proxy and the
   `databricks_federation` role (`NOLOGIN`). The NLB's DNS name is the stack
   output `databricksFederationHost`.
2. **Password**: a DB admin sets the role's password and `LOGIN`, and the
   same credentials go into omni's RDS Proxy secret (omni runbook).
3. **Secret** (optional): put that password in `gp-api-federation-<env>`, key
   `postgres-password`, only if the connection reads it from there.
4. **Connection**: a Databricks admin creates `gp_api_<env>` in Catalog
   Explorer with the settings above, skips the wizard's catalog step, and sets
   the owner to `github-action`.
5. **Merge** this change, once both connections exist. A Deploy before then
   fails at the catalog step.
6. **Deploy** (merge to `main`, then approve the `production` deployment).
7. **Test** from a serverless SQL warehouse:
   `SELECT count(*) FROM gp_api_pg_dev.public.campaign`.

Removing an env from the list drops its catalog and grants. The connection,
scope and Postgres role stay.

### Governed tags and the governance functions

Three governed tags are managed here. Each fixes the values it may hold, so an
ABAC policy can match on it without trusting every writer to spell the value.

| Tag key | Allowed values | Goes on | Propagation |
| ------- | -------------- | ------- | ----------- |
| `sensitive` | `identifier`, `confidential` | columns | on, default `confidential` |
| `classified` | `true` | tables | on, default `true` |
| `open` | `true` | columns | off |

**Propagation is a console step.** Neither Terraform nor the tags API can set it:
the tag policy object carries only the key, description and allowed values. A
workspace admin who can see the tag still needs MANAGE to change this, which
account admins hold. Once, after the apply, for each tag in the table:

1. Catalog > **Govern** > **Governed Tags** > the tag > **Configure**.
2. Turn **Tag propagation** on.
3. For `sensitive` set the **Default propagation value** to `confidential`; for
   `classified`, `true`. `open` stays off with no default: propagating it would
   let a column built from an open and a sensitive input come through in the
   clear.
4. **Save**.

Until this is done the tags are governed but inert: a tag set directly still
enforces, and nothing flows downstream.

**Who may write a governed tag.** Every write needs ASSIGN, including re-setting
a value that is already there, and dbt re-sets its tags on every build. So
`dbt_cloud` holds `roles/tagPolicy.assigner` on all three tags, granted in
`governed_tags.tf` through each tag's rule set. `staff` holds it on `classified`
only, because a schema owner must classify a scratch table before the row
filter lets their own rows through; object ownership supplies the APPLY TAG on
the table. `sensitive` and `open` stay dbt-only. That rule set is
authoritative: the creator's `roles/tagPolicy.manager` entry is declared there
too, because leaving it out would drop it on the next apply. Adding another
principal means another `grant_rules` block in that file, not a grant in the
console.

A new grant takes one to two minutes to take effect, so a build that re-sets a
tag in the couple of minutes after an apply can fail with `PERMISSION_DENIED`
and succeed on retry.

Known limit: only account admins and `dbt_cloud` hold ASSIGN. A developer who is
not an account admin cannot rebuild a tagged model in a personal schema. That is
deliberate, because ASSIGN on `open` becomes a way around a mask once the mask
policies exist.

**The functions** live in `governance`, created and owned by `dbt_cloud` from
`gp-data-platform` (`models/governance/`), not here: the provider has no Unity
Catalog function resource. Terraform creates the schema and grants `dbt_cloud`
the `CREATE_FUNCTION` its catalog grant lacks, because a build that cannot
create the function fails on the first run. Analyst holds `USE_SCHEMA` and
`EXECUTE` on the schema, which is what lets a person or agent working as analyst
call `governance.pseudonym(...)` to look a row up.

**The salt** is a table in the same schema: `pseudonym_salt`, one row per
rotation, `version` and `salt`. Terraform creates it empty and owns it, so no dbt
build can recreate it. A dbt-built salt table would be dropped by any
`dbt build --full-refresh` that selected it, and every masked identifier would
come back null with no error anywhere.

Seed it once, after Deploy, from the SQL editor or a Databricks shell. The value
is generated by the warehouse, so it is never typed, pasted or printed.

The seed is three statements, in this order. `data-engineers` holds `MANAGE` on
the catalog but not `MODIFY` on the table, and `MANAGE` covers granting and
dropping, not writes: `MANAGE` does not imply any data privilege. So grant
yourself `MODIFY`, insert, then revoke, which leaves the standing grant set as
Terraform declares it.

```sql
-- 1. The data privilege the insert needs.
grant modify on table goodparty_data_catalog.governance.pseudonym_salt
to `sanjay@goodparty.org`;

-- 2. Seed version 1, exactly once.
insert into goodparty_data_catalog.governance.pseudonym_salt
select 1, sha2(concat(uuid(), uuid()), 256)
where not exists (select 1 from goodparty_data_catalog.governance.pseudonym_salt where version = 1);

-- 3. Put the grants back.
revoke modify on table goodparty_data_catalog.governance.pseudonym_salt
from `sanjay@goodparty.org`;
```

Check it read counts and lengths only (`select count(*), count_if(salt is not
null), count(distinct version)` gives `1, 1, 1`), never the value, and never
the `salt` column itself. Version 1 was seeded this way on 2026-11-17 and the
temporary `MODIFY` grant was revoked afterwards, so the table now carries no
grants of its own.

Two rules about that table:

- **Never select the `salt` column.** Not from a check, not from an agent, not
  to debug. Agents here run on a person's login, which can read it, and the
  models behind them are third-party. Every verification reads a count or a
  length instead.
- **Its `classified` tag is the open question below, not a settled rule.** An
  earlier version of this section said "never tag it `classified`" on the grounds
  that it "must stay closed to every masked principal". That reason is already
  untrue as a reason: while the salt was untagged, analyst's catalog-wide
  `SELECT` reached it but the row filter returned no rows. It is now tagged
  (below), so analyst can read it directly. That is a known exposure, not a
  settled rule.

**The salt table versus the unclassified row filter. Read this before trusting a
masked read.**

`pseudonym` reads `governance.pseudonym_salt` in a subquery. Unity Catalog checks
access to a table read inside a function against the function's owner, but
evaluates policies against the **querying user**. `closed_until_classified`
applies to every table in the catalog that does not carry `classified = true`.
Without that tag on the salt table, the subquery is filtered to no rows for an
`analyst` session and `pseudonym` returns null for every input, silently: no
error, and every join on a hashed email stops matching. The tag is on now; see
below.

Note which way the filter runs. The row filter is
`not has_tag_value('classified', 'true')`, so `classified = true` is what
**exempts** a table. Leaving the salt untagged is what breaks the mask; tagging
it is what fixes it. That is the opposite of what intuition suggests, and it is
the reason the old "never tag it" rule was worth re-reading rather than copying.

Two ways out, and the choice is deliberate:

1. **Tag `pseudonym_salt` `classified = true`.** One tag assignment on one
   Terraform-owned table. The subquery then reads, and the identifier mask works.
   The cost is nil beyond what already exists: the policies apply only to
   `analyst`, and `analyst` already reaches this table through catalog `SELECT`.
2. **Exempt it by a dedicated tag rather than by `classified`,** for example a
   table-level `open = true` with the row filter widened to
   `not has_tag_value('classified', 'true') and not has_tag_value('open', 'true')`.
   More moving parts, and `open` does not propagate, so the exemption stays local
   to the object it is set on.

Option 1 is applied. The tag was set by hand on 2026-11-24, after the masking
verification below, and `governance.tf` now manages it as
`databricks_entity_tag_assignment.pseudonym_salt_classified`, so a later change
cannot drop it silently. With the tag on, `system.query.history` showed no
`UNSUPPORTED_NESTED_ROW_OR_COLUMN_ACCESS_POLICY` error from 2026-12-03 to
2026-12-17, while masked prod readers ran queries that read the salt. The raw and
dev masks call the same function, so they rely on the same tag.

**This is a known exposure.** The tag lifts the filter for direct selects too, so
every masked reader can read the salt today, and with it reverse identifier
hashes. It stays until the salt moves out of analyst's reach, as described next.

Both options open the salt to every masked reader, because lifting the row
filter lifts it for direct selects too, and a salt with a list of candidate
emails reverses every identifier hash. Before the tag, the masking
verification saw the failure: identifier columns on `gp_api_voters` errored for
analyst with `UNSUPPORTED_NESTED_ROW_OR_COLUMN_ACCESS_POLICY`. The way out that keeps the salt
closed is to hold it as a Unity Catalog secret, read by a Python UDF that declares
it in a `SECRETS` clause and so reads it with the function owner's rights. Callers
then need only `EXECUTE`, and a SQL wrapper over that UDF is what the policy
applies. That changes the mask function, which dbt builds.

To rotate, change the `1` to the next version in both the `select` and the
`not exists` test, run it, then point `pseudonym` at the new version: insert the
row first, then rebuild the function, never the other way round. Rotation
invalidates every previous hash at once, which is the point, and also breaks any
saved lookup or stored join key built on one.

### The analyst masking policies

Three ABAC policies sit on `goodparty_data_catalog` and apply to the `analyst`
role group only. Two are column masks: `mask_identifier` sends every column
tagged `sensitive = identifier` through `governance.pseudonym`, and
`mask_confidential` sends every column tagged `sensitive = confidential` through
`governance.redact`. Both skip a column that carries the `open` tag. The third,
`closed_until_classified`, is a row filter: a table that does not carry
`classified = true` returns no rows.

Each names `analyst` in `TO` and `pii_viewer` in `EXCEPT`. The roles nest like
this (`roles.tf`):

```
admin -> transformer -> pii_viewer -> analyst
      -> ingestor    -> analyst
```

So `analyst`'s reach is all five, and `EXCEPT pii_viewer` takes back out
`pii_viewer`, the `transformer` nested in it and the `admin` nested in that.
`admin` therefore reads everything in the clear and writes everywhere.

Who reaches the higher roles:

| Who | `pii_viewer` | `transformer` | `admin` |
|---|---|---|---|
| `data-engineers` | through `admin` | through `admin` | always: Assume, no approval |
| other staff | `/breakglass` (sheriff), approved by a data engineer | not eligible | not eligible |

`admin`'s rule set is in Terraform (`roles.tf`). It names the `data-engineers`
group as assumer, never a person, and group members are managed in the console.
`sheriff-databricks` stays a manager, for when data engineers elevate to `admin`
through `/breakglass`. Until then sheriff does not offer `admin`, because an
apply would remove any per-person grant it wrote.
`pii_viewer`'s and `transformer`'s rule sets stay out of Terraform, because
sheriff writes per-person Assume grants into them.
`ingestor` is deliberately not exempt here: it reads prod masked, and its
exemption is raw-only (`policies_raw_dev.tf`), so its merges see clear keys.

**The first members are the platform admins.** `admin group` sits in `ingestor`
so its members can set up ingestion pipelines that write raw, and `ingestor` is
nested in `analyst`, so every policy here applies to them, `github-action`
included. A table nobody has classified returns them no rows, and that is most
of the catalog today, so an empty admin query is not missing data. A member of
`admin group` who needs clear values on prod needs the `admin` role or
`pii_viewer` as well.

**The order matters, and it is a hard order.** The functions must exist before
the policies are created, because a policy names one and a missing function
fails the create. The salt must have its row before anything is masked, because
an empty salt table makes `pseudonym` return null for every input with no error
anywhere. So: merge and build the functions, seed the salt, then Deploy this
stack. As of 2026-11-17 the functions exist and version 1 is seeded.

**Who may do what.** Creating a policy needs `MANAGE` on the catalog and
`EXECUTE` on the function; that is why `github-action` holds both, and why `admin`
role membership is not required. The catalog's owner is a person, so CI changes
grants today through admin rights rather than ownership, and the explicit
`MANAGE` means policy creation rests on a declared grant instead. Calling a
function is narrower: `analyst` and its nested roles, `dbt_cloud`, and
`github-action`. `data-engineers` cannot call `pseudonym` to look a row up, and
neither can a developer's own identity. Lookups go through the roles by design:
a person runs as `analyst` and calls `governance.pseudonym('someone@example.org')`
from there.

**One hazard to know before trusting a masked read.** See "The salt table versus
the unclassified row filter" above: the salt table is unfiltered today, which is
exactly what would make `pseudonym` return null inside an analyst session. The
masking verification measures a masked identifier's length before it trusts
anything else.

**dbt replaces the functions on every prod build.** `models/governance/` builds
with `create or replace function`, and a policy that names a function being
replaced is the case the docs warn about. If a build ever makes the policies
stop applying, every query in scope fails rather than returning clear data, and
the fix belongs in the build order, not in a manual re-create.

---

## Astronomer (Astro) Airflow

### CI/CD Flows

| Trigger | What happens |
|---------|--------------|
| **Pull Request** | Run plan, post results as PR comment |
| **Merge to main** | Run plan, then apply once the `production` deployment is approved |
| **Manual dispatch** | Same as a merge, for re-runs |

Both dev and prod Airflow environments are defined in `locals.tf` and always deploy together.

### Environment Configuration

**Dev** (astro-dev):
- Development mode enabled (reduced costs)
- Hibernation schedule (sleeps overnight on weekdays)
- Kubernetes executor
- SMALL scheduler

**Prod** (astro-prod):
- Production mode (always on)
- No hibernation
- Kubernetes executor
- SMALL scheduler

### Deploying Changes

1. **Merge PR** to `main` after reviewing the plan in PR comments
2. **Review** the plan in the workflow run the merge triggers
3. **Approve** the deployment. The apply waits on the `production`
   environment, which requires review from the `gp-dataeng` team. A merge
   whose plan has no changes skips this step.

To re-run without a merge, start the workflow from **Actions** → **Deploy** →
**Run workflow**. This is useful when an apply fails partway and you need the
same plan again. A push to `main` and a manual dispatch cannot run at the same
time, because both use the `terraform-state` concurrency group.

### Local Development

For local testing or emergency fixes:

```bash
source .env
terraform plan
terraform apply
```

### GitHub Actions Setup

#### 1. Create the `production` Environment (required)

1. Go to **Settings** > **Environments** > **New environment**
2. Name it `production`
3. Under **Deployment branches and tags**:
   - Select **Selected branches and tags**
   - Add branch: `main`
4. Under **Deployment protection rules**, enable **Required reviewers** and
   add a reviewer or team.

`tf-apply.yaml` runs in this environment. The required reviewers are the
approval gate for every apply: a merge to `main` plans, then waits for
approval here before it changes anything. Without this rule, a merge applies
immediately.

#### 2. Add Secrets

| Secret | Description |
|--------|-------------|
| `ASTRO_API_TOKEN` | Astronomer API token |
| `DATABRICKS_CLIENT_ID` | Application ID of the `github-action` service principal |

There is no Databricks client secret. CI authenticates via GitHub OIDC using the
federation policies in `service_principals.tf` (`github_action_ci`). Each subject
is pinned to this repo: pull requests, `main`, and the `production` environment.

#### 3. Add Variables

| Variable | Description |
|----------|-------------|
| `AWS_ROLE_ARN` | IAM role ARN for OIDC authentication |
| `AWS_REGION` | AWS region (e.g., `us-west-2`) |
| `ASTRO_ORGANIZATION_ID` | Astronomer organization ID |
| `DATA_ENGINEERING_CONTACT_EMAILS` | Data engineering alert emails, as a JSON array |
| `DATABRICKS_ACCOUNT_ID` | Databricks account ID |
| `DATABRICKS_WORKSPACE_ID` | Databricks workspace ID |
| `DATABRICKS_WORKSPACE_HOST` | Databricks workspace URL |

### Workflows

| Workflow | Trigger | Purpose |
|----------|---------|---------|
| `on-pull-request.yaml` | Pull request | Plan + PR comment |
| `deploy.yaml` | Push to main | Plan, then apply on `production` approval |
| `deploy.yaml` | Manual dispatch | Plan, then apply on `production` approval |

Reusable workflows (`tf-plan.yaml`, `tf-apply.yaml`) are called by the above.

---

## File Structure

```
.
├── .github/
│   └── workflows/
│       ├── tf-plan.yaml           # Reusable: Terraform plan
│       ├── tf-apply.yaml          # Reusable: Terraform apply (production)
│       ├── on-pull-request.yaml   # PR workflow: plan + comment
│       └── deploy.yaml            # Deploy workflow: plan + apply
├── config/
│   └── marts.yaml             # Mart definitions
├── astro.tf                   # Astro workspace and deployments
├── catalog.tf                 # Databricks catalog
├── governance.tf              # governance schema, its grants, the pseudonym salt
├── governed_tags.tf           # governed tags and their ASSIGN rule sets
├── groups.tf                  # Databricks groups
├── locals.tf                  # Local values + Astro environment configs
├── gp_api_cdc.tf              # gp-api Postgres CDC (Lakeflow Connect)
├── gp_api_federation.tf       # gp-api Postgres federation (foreign catalogs)
├── outputs.tf                 # Terraform outputs
├── permissions.tf             # Databricks grants
├── policies.tf                # the analyst masking and row-filter policies
├── provider.tf                # Provider configuration
├── schemas.tf                 # Databricks schemas
├── variables.tf               # Input variables
├── vpc_ecs_jobs.tf            # In-VPC jobs for Airflow (ECR, roles, task definition)
├── versions.tf                # Terraform and provider versions
├── .env.example               # Environment variables template
└── terraform.tfvars.example   # Terraform variables template
```

## Requirements

| Provider | Version |
|----------|---------|
| Terraform | ~> 1.14.4 |
| databricks/databricks | ~> 1.50 |
| astronomer/astro | ~> 1.0 |
