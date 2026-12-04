# Catalog-level permissions - grant USE_CATALOG to all account-level groups
resource "databricks_grants" "catalog_main" {
  catalog = databricks_catalog.main.name

  # Mart reader groups get catalog access
  dynamic "grant" {
    for_each = databricks_group.mart_readers_account
    content {
      principal  = grant.value.display_name
      privileges = ["USE_CATALOG"]
    }
  }

  # dbt-developers get catalog access and can create schemas
  grant {
    principal  = databricks_group.dbt_developers_account.display_name
    privileges = ["USE_CATALOG", "CREATE_SCHEMA"]
  }

  # dbt_cloud service principal gets full access across entire catalog
  grant {
    principal  = data.databricks_service_principal.dbt_cloud.application_id
    privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "MODIFY", "CREATE_TABLE", "CREATE_SCHEMA"]
  }

  # USE_CATALOG only. Catalog-wide SELECT reached the finance schemas, and this
  # principal has run no query and read no table in 90 days. Note for whoever
  # revives the staging environment: its dbt_staging grants below carry no
  # SELECT, so the catalog grant was doing that work and will need replacing.
  grant {
    principal  = databricks_service_principal.dbt_cloud_staging.application_id
    privileges = ["USE_CATALOG"]
  }

  # Airbyte creates its own per-source landing schema (airbyte_source*) on first
  # sync and owns it, so table/volume privileges follow from ownership rather
  # than grants here. The Databricks destination writes through Unity Catalog
  # staging volumes, which a Terraform-owned schema would not cover.
  grant {
    principal  = data.databricks_service_principal.airbyte.application_id
    privileges = ["USE_CATALOG", "CREATE_SCHEMA"]
  }

  # Existing groups get catalog access
  grant {
    principal  = data.databricks_group.account_users.display_name
    privileges = ["USE_CATALOG"]
  }

  grant {
    principal  = data.databricks_group.admin_group.display_name
    privileges = ["USE_CATALOG"]
  }

  # No USE_SCHEMA: it inherits into every schema, finance included. Mart access
  # comes from this group's mart_*_readers membership instead.
  grant {
    principal  = data.databricks_group.data_users.display_name
    privileges = ["USE_CATALOG"]
  }

  # USE_CATALOG and USE_SCHEMA are not a widening. This group's reads have been
  # riding on its members' data users membership for the traversal privileges,
  # which the grant above no longer carries; MANAGE implies neither. Without
  # them the SELECT here reaches nothing outside the marts.
  grant {
    principal  = data.databricks_group.data_engineers.display_name
    privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "MANAGE"]
  }

  # dbt-users get catalog access and can create schemas
  grant {
    principal  = data.databricks_group.dbt_users.display_name
    privileges = ["USE_CATALOG", "CREATE_SCHEMA"]
  }

  # USE_CATALOG only. Catalog-wide SELECT reached the finance schemas; the
  # schemas this principal actually reads are granted individually below.
  grant {
    principal  = data.databricks_service_principal.ai_infra.application_id
    privileges = ["USE_CATALOG"]
  }

  # zapier service principal gets catalog access for zapier_exports schema
  grant {
    principal  = data.databricks_service_principal.zapier.application_id
    privileges = ["USE_CATALOG"]
  }

  # github-action service principal for CI/CD. MANAGE is what lets CI create ABAC
  # policies on the catalog: policy DDL needs MANAGE on the securable, next to
  # EXECUTE on the function each policy names (governance.tf). The catalog's owner
  # is a person, so today this principal changes grants through admin rights
  # rather than ownership; declaring MANAGE means policy creation rests on a grant
  # in this file instead of on that membership.
  grant {
    principal  = data.databricks_service_principal.github_action.application_id
    privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "CREATE_SCHEMA", "MANAGE"]
  }

  # airflow service principals can create and own their own schemas
  dynamic "grant" {
    for_each = databricks_service_principal.airflow
    content {
      principal  = grant.value.application_id
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "CREATE_SCHEMA"]
    }
  }

  # Governance roles. Each grant is what that role adds on top of inherited ones.
  # analyst builds in dev; a prod schema comes from a build principal or an admin.
  grant {
    principal  = databricks_group.role_analyst.display_name
    privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT"]
  }

  grant {
    principal  = databricks_group.role_ingestor.display_name
    privileges = ["CREATE_SCHEMA", "CREATE_TABLE", "CREATE_VOLUME", "MODIFY"]
  }

  grant {
    principal  = databricks_group.role_transformer.display_name
    privileges = ["CREATE_SCHEMA", "CREATE_TABLE", "MODIFY"]
  }

  grant {
    principal  = databricks_group.role_admin.display_name
    privileges = ["MANAGE"]
  }

  depends_on = [
    databricks_group.mart_readers_account,
    databricks_group.dbt_developers_account,
    databricks_group.role_analyst,
    databricks_group.role_ingestor,
    databricks_group.role_transformer,
    databricks_group.role_admin
  ]
}

# =============================================================================
# External Location Permissions
# =============================================================================

data "databricks_external_location" "storage" {
  name = "db_s3_external_databricks-s3-ingest-dbca4"
}

resource "databricks_grants" "external_location_storage" {
  external_location = data.databricks_external_location.storage.id

  grant {
    principal  = data.databricks_service_principal.github_action.application_id
    privileges = ["CREATE_MANAGED_STORAGE"]
  }

  grant {
    principal  = data.databricks_group.data_engineers.display_name
    privileges = ["CREATE_EXTERNAL_TABLE", "READ_FILES", "WRITE_FILES"]
  }

  # The L2 voter-file DAG reads the archives it stages in this bucket via read_files.
  # Read only: it writes to S3 with AWS credentials, not through Unity Catalog.
  dynamic "grant" {
    for_each = databricks_service_principal.airflow
    content {
      principal  = grant.value.application_id
      privileges = ["READ_FILES"]
    }
  }
}

resource "databricks_grants" "catalog_segment_storage" {
  catalog = databricks_catalog.segment_storage.name

  grant {
    principal  = databricks_service_principal.segment_storage.application_id
    privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "CREATE_SCHEMA", "CREATE_TABLE"]
  }

  grant {
    principal  = data.databricks_service_principal.dbt_cloud.application_id
    privileges = ["EXECUTE", "READ_VOLUME", "SELECT", "USE_CATALOG", "USE_SCHEMA"]
  }

  grant {
    principal  = databricks_service_principal.dbt_cloud_staging.application_id
    privileges = ["EXECUTE", "READ_VOLUME", "SELECT", "USE_CATALOG", "USE_SCHEMA"]
  }

  grant {
    principal  = data.databricks_group.data_engineers.display_name
    privileges = ["EXECUTE", "READ_VOLUME", "SELECT", "USE_CATALOG", "USE_SCHEMA"]
  }
}

# =============================================================================
# System Tables Permissions
# =============================================================================

resource "databricks_grant" "system_catalog_data_engineers" {
  catalog = "system"

  principal  = data.databricks_group.data_engineers.display_name
  privileges = ["USE_CATALOG"]
}

resource "databricks_grant" "system_access_schema_data_engineers" {
  schema = "system.access"

  principal  = data.databricks_group.data_engineers.display_name
  privileges = ["USE_SCHEMA"]
}

resource "databricks_grant" "system_access_audit_data_engineers" {
  table = "system.access.audit"

  principal  = data.databricks_group.data_engineers.display_name
  privileges = ["SELECT"]
}

# Mart schema permissions - each reader group and dbt-developers get read access
resource "databricks_grants" "mart_schemas" {
  for_each = local.marts_map

  schema = databricks_schema.marts[each.key].id

  grant {
    principal = databricks_group.mart_readers_account[each.key].display_name
    privileges = [
      "USE_SCHEMA",
      "SELECT"
    ]
  }

  # Skipped for the finance mart: its audience is business and finance ops, and
  # dbt_developers holds no catalog-level SELECT, so withholding the schema grant
  # is what actually keeps the group out.
  dynamic "grant" {
    for_each = each.key == local.finance_mart ? [] : [1]
    content {
      principal = databricks_group.dbt_developers_account.display_name
      privileges = [
        "USE_SCHEMA",
        "SELECT"
      ]
    }
  }

  # dbt_cloud service principal gets write access to create and manage tables/views
  # CREATE_TABLE covers both tables and views in privilege model 1.0
  # SELECT is granted at catalog level for read access across all schemas
  grant {
    principal = data.databricks_service_principal.dbt_cloud.application_id
    privileges = [
      "USE_SCHEMA",
      "CREATE_TABLE",
      "MODIFY"
    ]
  }

  # github-action service principal for CI/CD (read-only for terraform plan)
  grant {
    principal = data.databricks_service_principal.github_action.application_id
    privileges = [
      "USE_SCHEMA",
      "SELECT"
    ]
  }

  # Replaces ai-infra's catalog-wide SELECT with the marts it actually reads.
  # An allowlist rather than a finance carve-out, so a new mart is private to
  # this principal until someone adds it deliberately.
  dynamic "grant" {
    for_each = contains(local.ai_infra_mart_reads, each.key) ? [1] : []
    content {
      principal = data.databricks_service_principal.ai_infra.application_id
      privileges = [
        "USE_SCHEMA",
        "SELECT"
      ]
    }
  }

  depends_on = [
    databricks_group.mart_readers_account,
    databricks_group.dbt_developers_account
  ]
}

# Singular grant won't clobber grants set outside Terraform
resource "databricks_grant" "model_predictions_ml_users" {
  schema = databricks_schema.model_predictions.id

  principal = data.databricks_group.ml_users.display_name
  privileges = [
    "USE_SCHEMA",
    "CREATE_MODEL",
    "CREATE_MODEL_VERSION"
  ]
}

# Singular grant won't clobber grants set outside Terraform.
# dbt-users is the dbt Cloud CI/transform principal group. It needs EXECUTE to
# load the viability MLflow models in the int__civics_viability_scoring waterfall
# (DATA-1938). Granted at the SCHEMA level so all current and future models are
# covered: a per-model EXECUTE grant existed only on viabilitywithopponentdata,
# so CI broke when the other four waterfall models were copied in without it.
resource "databricks_grant" "model_predictions_dbt_users" {
  schema = databricks_schema.model_predictions.id

  principal = data.databricks_group.dbt_users.display_name
  privileges = [
    "USE_SCHEMA",
    "EXECUTE"
  ]
}

# ml-users get everything in sandbox
resource "databricks_grant" "sandbox_ml_users" {
  schema = "${databricks_catalog.main.name}.sandbox"

  principal  = data.databricks_group.ml_users.display_name
  privileges = ["ALL_PRIVILEGES"]
}

# Zapier exports schema permissions
resource "databricks_grants" "exports_zapier_schema" {
  schema = databricks_schema.exports_zapier.id

  # zapier service principal gets read-only access
  grant {
    principal = data.databricks_service_principal.zapier.application_id
    privileges = [
      "USE_SCHEMA",
      "SELECT"
    ]
  }

  # dbt-users get create/modify access
  grant {
    principal = data.databricks_group.dbt_users.display_name
    privileges = [
      "USE_SCHEMA",
      "SELECT",
      "CREATE_TABLE",
      "MODIFY"
    ]
  }

  # dbt_cloud service principal also gets write access for automation
  grant {
    principal = data.databricks_service_principal.dbt_cloud.application_id
    privileges = [
      "USE_SCHEMA",
      "CREATE_TABLE",
      "MODIFY"
    ]
  }

  # data users get read-only access
  grant {
    principal = data.databricks_group.data_users.display_name
    privileges = [
      "USE_SCHEMA",
      "SELECT"
    ]
  }

}

# No table resource exists here on purpose: each environment's job creates and owns
# its per-flow send-log tables, and ownership isolates dev from prod. The lost-table
# guard lives in the app (an empty log on a non-first run fails the run).
resource "databricks_grants" "reverse_etl_schema" {
  schema = databricks_schema.reverse_etl.id

  dynamic "grant" {
    for_each = databricks_service_principal.airflow
    content {
      principal  = grant.value.application_id
      privileges = ["CREATE_TABLE"]
    }
  }
}

# =============================================================================
# Gold-match daily loop (model_predictions)
# =============================================================================
# Singular form: the schema is managed here but its grant set is not (dbt Cloud
# and others hold grants the plural form would revoke). Schema-level so the
# run-log and quarantine tables, created at activation, inherit it. Prod only:
# the matcher has no dev tables, so a dev rehearsal must stay unable to write.
resource "databricks_grant" "model_predictions_airflow_prod" {
  schema     = databricks_schema.model_predictions.id
  principal  = databricks_service_principal.airflow["airflow"].application_id
  privileges = ["MODIFY"]
}

# =============================================================================
# people-api Serving Table Permissions
# =============================================================================

# Interim read access for the gp-api application. Its own mart passes the raw L2
# record through, but the app's queries are written against the people-db column
# names, which only the m_people_api__* serving models carry. Scoped to those two
# tables so the rest of the dbt working schema stays closed. Remove once the
# mart serves the same shape.
#
# Singular grants: the dbt schema carries grants set outside Terraform.
resource "databricks_grant" "dbt_schema_gp_api" {
  schema = "${databricks_catalog.main.name}.dbt"

  principal  = databricks_service_principal.gp_api.application_id
  privileges = ["USE_SCHEMA"]
}

resource "databricks_grant" "people_api_serving_gp_api" {
  for_each = toset(["m_people_api__voter", "m_people_api__district"])

  table = "${databricks_catalog.main.name}.dbt.${each.value}"

  principal  = databricks_service_principal.gp_api.application_id
  privileges = ["SELECT"]
}

# =============================================================================
# SQL Warehouse Permissions
# =============================================================================

data "databricks_sql_warehouse" "starter" {
  name = "Serverless Starter Warehouse"
}

resource "databricks_permissions" "sql_warehouse_starter" {
  sql_endpoint_id = data.databricks_sql_warehouse.starter.id

  # Note: admins group has CAN_MANAGE by default (built-in, cannot be modified)

  access_control {
    group_name       = "users"
    permission_level = "CAN_USE"
  }

  access_control {
    service_principal_name = databricks_service_principal.segment_storage.application_id
    permission_level       = "CAN_USE"
  }

  # The Airflow DAGs' SQL (election-api sync, BallotReady extract, gold match) runs on this
  # warehouse as the airflow SPs (prod `airflow`, dev `airflow_dev`), so both need CAN_USE.
  dynamic "access_control" {
    for_each = databricks_service_principal.airflow
    content {
      service_principal_name = access_control.value.application_id
      permission_level       = "CAN_USE"
    }
  }

  # Analytics governance loop reads the two dbt tables from this warehouse.
  access_control {
    service_principal_name = databricks_service_principal.product_analytics.application_id
    permission_level       = "CAN_USE"
  }

  # Warehouse access by role: analyst and every role nested in it, delegate
  # included, reach Starter through this one entry.
  access_control {
    group_name       = databricks_group.role_analyst.display_name
    permission_level = "CAN_USE"
  }

  # Each raw source's loader connects over this warehouse like the DAGs do.
  dynamic "access_control" {
    for_each = databricks_group.raw_source_ingestor
    content {
      group_name       = access_control.value.display_name
      permission_level = "CAN_USE"
    }
  }

  # Edge to the SPs' and groups' workspace assignments so the workspace-scoped grant doesn't run
  # before they're workspace members (matches sigma_pov/agent below). The assignment, not just
  # the group: a display_name reference carries no ordering, so without this the permissions API
  # can be asked for a group that is not yet assigned to the workspace.
  depends_on = [
    databricks_mws_permission_assignment.airflow,
    databricks_mws_permission_assignment.product_analytics,
    databricks_mws_permission_assignment.raw_source_ingestor,
    databricks_group.role_analyst,
  ]
}

# CAN_USE on the Sigma BI warehouse (databricks_sql_endpoint.sigma in warehouses.tf).
resource "databricks_permissions" "sql_warehouse_sigma_pov" {
  sql_endpoint_id = databricks_sql_endpoint.sigma.id

  access_control {
    service_principal_name = databricks_service_principal.sigma.application_id
    permission_level       = "CAN_USE"
  }

  depends_on = [databricks_mws_permission_assignment.sigma]
}

# CAN_USE on each product agent warehouse for its matching SP.
resource "databricks_permissions" "agent_warehouse" {
  for_each        = local.agent_products
  sql_endpoint_id = databricks_sql_endpoint.agent[each.key].id

  access_control {
    service_principal_name = databricks_service_principal.agent[each.key].application_id
    permission_level       = "CAN_USE"
  }

  depends_on = [databricks_mws_permission_assignment.agent]
}

# CAN_USE on the gp-api application warehouse (databricks_sql_endpoint.gp_api).
resource "databricks_permissions" "sql_warehouse_gp_api" {
  sql_endpoint_id = databricks_sql_endpoint.gp_api.id

  access_control {
    service_principal_name = databricks_service_principal.gp_api.application_id
    permission_level       = "CAN_USE"
  }

  depends_on = [databricks_mws_permission_assignment.gp_api]
}

# =============================================================================
# Token (PAT) Permissions
# =============================================================================
# Manage who can create and use Personal Access Tokens

resource "databricks_permissions" "token_usage" {
  authorization = "tokens"

  # Note: admins group has CAN_MANAGE by default (built-in, cannot be modified)

  # Service principals that need token access
  access_control {
    service_principal_name = data.databricks_service_principal.ai_infra.application_id
    permission_level       = "CAN_USE"
  }

  access_control {
    service_principal_name = data.databricks_service_principal.looker_studio.application_id
    permission_level       = "CAN_USE"
  }

  access_control {
    service_principal_name = databricks_service_principal.dbt_cloud_staging.application_id
    permission_level       = "CAN_USE"
  }

  access_control {
    service_principal_name = databricks_service_principal.sigma.application_id
    permission_level       = "CAN_USE"
  }

  # Groups that can create/use tokens
  access_control {
    group_name       = data.databricks_group.token_users.display_name
    permission_level = "CAN_USE"
  }

  access_control {
    group_name       = data.databricks_group.dbt_users.display_name
    permission_level = "CAN_USE"
  }

}

# =============================================================================
# Secret Scope Permissions
# =============================================================================

resource "databricks_secret_acl" "dbt_cloud_staging_secrets_dev" {
  principal  = databricks_service_principal.dbt_cloud_staging.application_id
  permission = "READ"
  scope      = "dbt-secrets-dev"
}

# =============================================================================
# File-level Permissions
# =============================================================================

resource "databricks_sql_permissions" "select_any_file" {
  any_file = true

  privilege_assignments {
    principal  = data.databricks_group.dbt_users.display_name
    privileges = ["SELECT"]
  }

  privilege_assignments {
    principal  = data.databricks_service_principal.dbt_cloud.application_id
    privileges = ["SELECT"]
  }

  privilege_assignments {
    principal  = databricks_service_principal.dbt_cloud_staging.application_id
    privileges = ["SELECT"]
  }
}

# =============================================================================
# dbt Cloud Staging Schema Permissions
# =============================================================================

resource "databricks_grants" "dbt_staging_schema" {
  schema = databricks_schema.dbt_staging.id

  grant {
    principal = databricks_service_principal.dbt_cloud_staging.application_id
    privileges = [
      "USE_SCHEMA",
      "CREATE_TABLE",
      "MODIFY",
      "CREATE_FUNCTION"
    ]
  }

  grant {
    principal = data.databricks_group.data_engineers.display_name
    privileges = [
      "USE_SCHEMA",
      "EXECUTE"
    ]
  }
}

# =============================================================================
# Entity-Resolution Schema Permissions
# =============================================================================

# Prod only: dev creates and owns its own ER schema, while prod writes the
# pre-existing er_source. Each privilege earns its place because MANAGE implies
# none of the others: CREATE_TABLE for the dated vintages, READ/WRITE_VOLUME
# because matcha stages a parquet in er_source.matcha_staging before COPY INTO,
# MANAGE for the swap's DROP, and MODIFY because ALTER TABLE RENAME needs it on
# the table being renamed -- the live tables are owned by people, not this
# principal. Singular grant: the authoritative plural would revoke er_source's
# other grants.
resource "databricks_grant" "er_source_airflow_prod" {
  schema     = "${databricks_catalog.main.name}.er_source"
  principal  = databricks_service_principal.airflow["airflow"].application_id
  privileges = ["CREATE_TABLE", "READ_VOLUME", "WRITE_VOLUME", "MODIFY", "MANAGE"]
}

# The L2 voter-file DAG rebuilds dbt_source.l2_s3_* with CREATE OR REPLACE TABLE as the
# prod airflow SP. The schema and every table in it are owned by the dbt_cloud SP, so the
# SP needs CREATE_TABLE to create a table and MODIFY to replace one it does not own:
# Unity Catalog refuses the REPLACE with "does not have MODIFY on Table", and MANAGE
# does not imply it. MANAGE is kept from #52; this DAG only ever CREATE OR REPLACEs, so
# it can likely go once the bootstrap has run and proved MODIFY alone suffices. Prod only:
# dev loads into a scratch schema it creates and therefore owns. Singular grant: the
# authoritative plural would revoke dbt_source's other grants (data-engineers, dbt-users).
resource "databricks_grant" "dbt_source_airflow_prod" {
  schema     = "${databricks_catalog.main.name}.dbt_source"
  principal  = databricks_service_principal.airflow["airflow"].application_id
  privileges = ["CREATE_TABLE", "MODIFY", "MANAGE"]
}

# =============================================================================
# ai-infra read scope
# =============================================================================
# Replaces the catalog-wide SELECT this principal used to hold, which reached
# the finance schemas along with everything else. These are the non-mart schemas
# it actually read over the last 90 days; the marts it reads are granted in
# mart_schemas above, finance excluded. Singular grants: the authoritative
# plural on these schemas would revoke everyone else's.
resource "databricks_grant" "ai_infra_read" {
  for_each = toset(local.ai_infra_read_schemas)

  schema     = "${databricks_catalog.main.name}.${each.value}"
  principal  = data.databricks_service_principal.ai_infra.application_id
  privileges = ["USE_SCHEMA", "SELECT"]
}

# The finance staging models are ephemeral, so dbt reads these raw tables
# directly when it builds mart_finance. dbt_cloud reaches them through its
# catalog-wide SELECT today; pinning it here means narrowing that grant later
# cannot silently break the finance build. Airbyte owns this schema, so a
# singular grant: nothing here claims authority over its other grants.
resource "databricks_grant" "airbyte_source_finance_dbt_cloud" {
  schema     = "${databricks_catalog.main.name}.airbyte_source_finance"
  principal  = data.databricks_service_principal.dbt_cloud.application_id
  privileges = ["USE_SCHEMA", "SELECT"]
}

# =============================================================================
# Raw source tag application
# =============================================================================
# The prod dbt build stamps `sensitive` on the raw columns its source YAML and
# the L2 seed declare, so tag propagation has something to carry the masks down
# from. `alter table ... alter column ... set tags` needs APPLY TAG; dbt_cloud
# already holds ASSIGN on the governed tags themselves, which is the other half.
# APPLY TAG grants tagging only: no read, no write, no MANAGE. It goes to
# transformer, which dbt_cloud is a member of, so the right sits on the role.
#
# Singular grants throughout. Every schema below carries grants this stack does
# not own -- airbyte_source and airbyte_source_finance belong to the airbyte
# principal, dbt_source and er_source carry airflow principals, and the two
# Segment schemas are inside a catalog whose grant set is authoritative above.
# An authoritative plural resource on any of them would revoke the rest.
locals {
  raw_source_tag_schemas = [
    "airbyte_source",
    "dbt_source",
    "er_source",
    "archives",
    "source_dsar",
    "airbyte_source_finance",
  ]
}

resource "databricks_grant" "raw_source_schema_transformer_apply_tag" {
  for_each   = toset(local.raw_source_tag_schemas)
  schema     = "${databricks_catalog.main.name}.${each.value}"
  principal  = databricks_group.role_transformer.display_name
  privileges = ["APPLY_TAG"]

  depends_on = [databricks_group_member.dbt_cloud_in_transformer]
}

# The Segment sources are declared in the same source YAML and will carry
# `sensitive` columns as the remaining source tagging lands. Without this the
# build's tag statement fails on those columns, and that fails the build.
resource "databricks_grant" "segment_source_schema_transformer_apply_tag" {
  for_each   = toset(["gp_api", "web_app"])
  schema     = "${databricks_catalog.segment_storage.name}.${each.value}"
  principal  = databricks_group.role_transformer.display_name
  privileges = ["APPLY_TAG"]

  depends_on = [databricks_group_member.dbt_cloud_in_transformer]
}

# =============================================================================
# raw and dev catalog permissions
# =============================================================================

# Declared as tables rather than as grant blocks, so who reaches raw is one list
# a reviewer can read and a test can assert, and so a missing principal is a
# missing row rather than a missing block.
locals {
  # raw holds the unmasked values, so every entry is an exception with a reason.
  # analyst is deliberately absent: it reads prod, and no policy attaches to raw
  # yet, so a prod view over raw would carry no mask either. Airflow and matcha
  # reach raw by assuming ingestor once roles replace their standing grants.
  raw_catalog_grants_base = {
    "dbt_cloud" = {
      principal  = data.databricks_service_principal.dbt_cloud.application_id
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "CREATE_SCHEMA"]
    }
    "pii_viewer" = {
      principal  = databricks_group.role_pii_viewer.display_name
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT"]
    }
    "ingestor" = {
      principal  = databricks_group.role_ingestor.display_name
      privileges = ["USE_CATALOG", "USE_SCHEMA", "CREATE_SCHEMA", "CREATE_TABLE", "MODIFY"]
    }
    # APPLY_TAG: the prod build, which runs as dbt_cloud in transformer, stamps
    # the `sensitive` tags the source YAML declares on raw loader tables.
    "transformer" = {
      principal  = databricks_group.role_transformer.display_name
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "CREATE_SCHEMA", "APPLY_TAG"]
    }
  }

  # Each raw source's role: USE_CATALOG only. Owning raw.<source> carries its
  # writes, and catalog-level USE_SCHEMA would reach every raw schema.
  raw_catalog_grants = merge(local.raw_catalog_grants_base, {
    for k, _ in local.raw_sources : "${k}_ingestor" => {
      principal  = databricks_group.raw_source_ingestor[k].display_name
      privileges = ["USE_CATALOG"]
    }
  })

  # dev holds personal and CI work, so everyone who builds reads and writes here.
  # No policy attaches to dev (policies.tf covers the prod catalog only), so a
  # relation built here from raw is held by these grants alone, not by a mask.
  dev_catalog_grants = {
    # USE_SCHEMA is not implied by creating a schema, and analyst has to use the
    # one it creates on its own first run.
    "analyst" = {
      principal  = databricks_group.role_analyst.display_name
      privileges = ["USE_CATALOG", "USE_SCHEMA", "CREATE_SCHEMA"]
    }
    "pii_viewer" = {
      principal  = databricks_group.role_pii_viewer.display_name
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT"]
    }
    "transformer" = {
      principal  = databricks_group.role_transformer.display_name
      privileges = ["USE_CATALOG", "CREATE_SCHEMA"]
    }
    "admin" = {
      principal  = databricks_group.role_admin.display_name
      privileges = ["USE_CATALOG", "USE_SCHEMA", "MANAGE"]
    }
    "dbt_cloud" = {
      principal  = data.databricks_service_principal.dbt_cloud.application_id
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT", "CREATE_SCHEMA", "CREATE_TABLE", "MODIFY"]
    }
    # Read-only, and not a dbt builder: the ci_<pr> schemas are owned by
    # dbt_cloud, which runs the build. This principal reads a dev relation for
    # the checks CI runs against one, and nothing more.
    "github_action" = {
      principal  = data.databricks_service_principal.github_action.application_id
      privileges = ["USE_CATALOG", "USE_SCHEMA", "SELECT"]
    }
    "dbt_developers" = {
      principal  = databricks_group.dbt_developers_account.display_name
      privileges = ["USE_CATALOG", "CREATE_SCHEMA"]
    }
  }
}

resource "databricks_grants" "catalog_raw" {
  catalog = databricks_catalog.raw.name

  dynamic "grant" {
    for_each = local.raw_catalog_grants
    content {
      principal  = grant.value.principal
      privileges = grant.value.privileges
    }
  }

  depends_on = [
    databricks_group.role_pii_viewer,
    databricks_group.role_ingestor,
    databricks_group.role_transformer
  ]
}

resource "databricks_grants" "catalog_dev" {
  catalog = databricks_catalog.dev.name

  dynamic "grant" {
    for_each = local.dev_catalog_grants
    content {
      principal  = grant.value.principal
      privileges = grant.value.privileges
    }
  }

  depends_on = [
    databricks_group.dbt_developers_account,
    databricks_group.role_analyst,
    databricks_group.role_pii_viewer,
    databricks_group.role_transformer,
    databricks_group.role_admin
  ]
}

# =============================================================================
# Metastore permissions
# =============================================================================

data "databricks_current_metastore" "this" {}

# Authoritative, so every grant on the metastore is listed here. The
# _workspace_admins_* groups are Databricks-generated, one per workspace, and
# their grants mirror what Databricks gave them on creation.
locals {
  workspace_admin_metastore_privileges = [
    "CREATE_CATALOG",
    "CREATE_CLEAN_ROOM",
    "CREATE_CONNECTION",
    "CREATE_EXTERNAL_LOCATION",
    "CREATE_PROVIDER",
    "CREATE_RECIPIENT",
    "CREATE_SHARE",
    "CREATE_STORAGE_CREDENTIAL",
  ]

  metastore_grants = {
    "workspace_admins_goodparty" = {
      principal  = "_workspace_admins_goodparty_3578414625112071"
      privileges = local.workspace_admin_metastore_privileges
    }
    "workspace_admins_workspace" = {
      principal  = "_workspace_admins_workspace_2986564930173093"
      privileges = local.workspace_admin_metastore_privileges
    }
    "workspace_admins_databricks_system_workspace" = {
      principal  = "_workspace_admins_databricks_system_workspace_7474659467896334"
      privileges = concat(local.workspace_admin_metastore_privileges, ["CREATE_SERVICE_CREDENTIAL"])
    }
    "account_users" = {
      principal  = "account users"
      privileges = ["USE_MARKETPLACE_ASSETS"]
    }
    # Lakeflow Connect pipelines running as ingestor record their source as
    # external lineage metadata, and skip it without this privilege.
    "ingestor" = {
      principal  = databricks_group.role_ingestor.display_name
      privileges = ["CREATE_EXTERNAL_METADATA"]
    }
    "hubspot_ingestor" = {
      principal  = databricks_group.raw_source_ingestor["hubspot"].display_name
      privileges = ["CREATE_EXTERNAL_METADATA"]
    }
    "amplitude_ingestor" = {
      principal  = databricks_group.raw_source_ingestor["amplitude"].display_name
      privileges = ["CREATE_EXTERNAL_METADATA"]
    }
  }
}

resource "databricks_grants" "metastore" {
  metastore = data.databricks_current_metastore.this.id

  dynamic "grant" {
    for_each = local.metastore_grants
    content {
      principal  = grant.value.principal
      privileges = grant.value.privileges
    }
  }

  depends_on = [databricks_group.role_ingestor]
}
