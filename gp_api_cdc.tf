# =============================================================================
# gp-api Postgres CDC (Lakeflow Connect)
# =============================================================================
# One integrated CDC pipeline per environment reads gp-api's Aurora replication
# slot and writes schema public into raw (raw.gp_api_dev, raw.gp_api). Each
# environment is its own raw source (raw_sources.tf), and its pipeline runs as
# that source's loader, so a leaked dev credential cannot write prod. The Unity
# Catalog connection, the Aurora role's password and the replication slot are
# made by hand (README), because a connection resource would put the Postgres
# password in state.

locals {
  gp_api_cdc = {
    dev = {
      schema = "gp_api_dev"
    }
    prod = {
      schema = "gp_api"
    }
  }

  gp_api_cdc_connected = {
    for env, cdc in local.gp_api_cdc : env => cdc
    if contains(var.gp_api_cdc_connected_envs, env)
  }

  # Secret columns that never land in raw. Adding one is a one-line change here,
  # followed by a full refresh of that table in the same update. Never list a
  # key column: the table fails with INGESTION_GATEWAY_KEY_COLUMN_NOT_SELECTED.
  gp_api_cdc_excluded_columns = {
    user = [
      "password",
      "password_reset_token",
    ]
    peerly_phone_list = [
      "token",
    ]
    outreach_email_sender = [
      "pending_forward_token_hash",
    ]
  }

  # Added and dropped columns and truncates re-copy the table instead of
  # stopping it. A table object's table_configuration replaces the
  # pipeline-level one as a whole, so every table object must repeat this.
  gp_api_cdc_auto_full_refresh_policy = {
    enabled            = true
    min_interval_hours = 1
  }
}

# Holds postgres-password, if the connection reads its password from there.
# The value is put by hand and never passes through Terraform.
resource "databricks_secret_scope" "gp_api_cdc" {
  for_each = local.gp_api_cdc
  name     = "gp-api-cdc-${each.key}"
}

# Everything below needs the connection, and a continuous pipeline starts the
# moment it is created, so an env joins gp_api_cdc_connected_envs only once its
# connection, raw schema and replication slot exist.

resource "databricks_secret_acl" "gp_api_cdc_loader" {
  for_each   = local.gp_api_cdc_connected
  scope      = databricks_secret_scope.gp_api_cdc[each.key].name
  principal  = databricks_service_principal.raw_source_loader[each.value.schema].application_id
  permission = "READ"

  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}

# Databricks requires USE_CONNECTION of whoever creates the pipelines (this
# repo's CI, as github-action) as well as of the principal they run as.
# Singular grants because databricks_grants rejects USE_CONNECTION on a
# connection: databricks/terraform-provider-databricks#5398.
resource "databricks_grant" "gp_api_cdc_connection_loader" {
  for_each           = local.gp_api_cdc_connected
  foreign_connection = "gp_api_cdc_${each.key}"
  principal          = databricks_service_principal.raw_source_loader[each.value.schema].application_id
  privileges         = ["USE_CONNECTION"]

  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}

resource "databricks_grant" "gp_api_cdc_connection_github_action" {
  for_each           = local.gp_api_cdc_connected
  foreign_connection = "gp_api_cdc_${each.key}"
  principal          = data.databricks_service_principal.github_action.application_id
  privileges         = ["USE_CONNECTION"]
}

resource "databricks_pipeline" "gp_api_cdc" {
  for_each = local.gp_api_cdc_connected
  name     = "gp-api-${each.key}-cdc"
  catalog  = databricks_catalog.raw.name
  schema   = databricks_schema.raw_source[each.value.schema].name
  channel  = "CURRENT"
  # A stopped pipeline leaves the slot unread, and Aurora keeps every change
  # log segment until it is read.
  continuous = true
  serverless = var.gp_api_cdc_serverless[each.key]

  configuration = {
    "pipelines.gateway.postgresql.partialRowUpdateMode" = "PIPELINE_LEVEL_ENFORCED"
  }

  ingestion_definition {
    connection_name = "gp_api_cdc_${each.key}"
    connector_type  = "CDC"
    # Databricks stores this on a Postgres CDC pipeline either way. Declared, so
    # a plan does not try to clear it.
    source_type = "POSTGRESQL"

    objects {
      schema {
        source_catalog      = "gpdb"
        source_schema       = "public"
        destination_catalog = databricks_catalog.raw.name
        destination_schema  = databricks_schema.raw_source[each.value.schema].name
      }
    }

    dynamic "objects" {
      for_each = local.gp_api_cdc_excluded_columns
      content {
        table {
          source_catalog      = "gpdb"
          source_schema       = "public"
          source_table        = objects.key
          destination_catalog = databricks_catalog.raw.name
          destination_schema  = databricks_schema.raw_source[each.value.schema].name
          table_configuration {
            exclude_columns = objects.value
            auto_full_refresh_policy {
              enabled            = local.gp_api_cdc_auto_full_refresh_policy.enabled
              min_interval_hours = local.gp_api_cdc_auto_full_refresh_policy.min_interval_hours
            }
          }
        }
      }
    }

    # gp-api's Prisma migration creates the publication; the slot script
    # creates the slot.
    source_configurations {
      catalog {
        source_catalog = "gpdb"
        postgres {
          slot_config {
            slot_name        = "databricks_lakeflow"
            publication_name = "databricks_lakeflow"
          }
        }
      }
    }

    table_configuration {
      scd_type = "SCD_TYPE_1"
      auto_full_refresh_policy {
        enabled            = local.gp_api_cdc_auto_full_refresh_policy.enabled
        min_interval_hours = local.gp_api_cdc_auto_full_refresh_policy.min_interval_hours
      }
    }

    # No full_refresh_window: a window holds every snapshot, including the
    # automatic ones after a migration, until its start hour, so a table could
    # stay stale for up to a day. Most tables snapshot in seconds.
  }

  event_log {
    catalog = databricks_catalog.raw.name
    schema  = databricks_schema.raw_source[each.value.schema].name
    name    = "gp_api_cdc_event_log"
  }

  # The run-as identity owns the tables the pipeline publishes.
  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader[each.value.schema].application_id
  }

  # Databricks sets the gateway's staging location itself, in a volume named
  # after the pipeline's own id, which is not known until the pipeline exists.
  # The provider does not treat it as server-set, so without this every plan
  # tries to clear it.
  lifecycle {
    ignore_changes = [ingestion_definition[0].data_staging_options]
  }

  depends_on = [
    databricks_grant.gp_api_cdc_connection_loader,
    databricks_grant.gp_api_cdc_connection_github_action,
    databricks_secret_acl.gp_api_cdc_loader,
    databricks_access_control_rule_set.raw_source_loader,
    databricks_grants.metastore,
  ]
}
