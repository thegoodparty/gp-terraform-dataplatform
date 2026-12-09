# =============================================================================
# DDHQ ingestion (Lakeflow Connect, Google Drive)
# =============================================================================
# DDHQ drops election results as CSVs in a shared Google Drive folder. The
# pipeline runs as sp_ddhq_loader, so raw.ddhq has one writer.
#
# The `ddhq_gcp_gdrive_ingestion` connection was made in the UI and stays out of
# Terraform: it holds the databricks-ddhq-ingest service account's JSON key
# (created by thegoodparty/ops deploy-gcp), which would otherwise sit in state.
# Singular grants because databricks_grants rejects privileges on a connection:
# databricks/terraform-provider-databricks#5398.
resource "databricks_grant" "ddhq_gdrive_connection" {
  foreign_connection = "ddhq_gcp_gdrive_ingestion"
  principal          = databricks_service_principal.raw_source_loader["ddhq"].application_id
  privileges         = ["USE_CONNECTION"]

  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}

resource "databricks_grant" "ddhq_gdrive_connection_github_action" {
  foreign_connection = "ddhq_gcp_gdrive_ingestion"
  principal          = data.databricks_service_principal.github_action.application_id
  privileges         = ["USE_CONNECTION"]
}

locals {
  ddhq_gdrive_folder_url = "https://drive.google.com/drive/folders/1vz1o0JYF-ZikQlj650Cxiz8x9Ka4qIiX"

  # Same file sets as the Airbyte streams these replace. The filters are
  # load-bearing: the folder also holds spreadsheets, which the connector
  # otherwise reads as CSV and fails on.
  ddhq_gdrive_tables = {
    election_results        = "goodparty_ddhq_[0-2][0-9][0-9][0-9][0-1][0-9][0-3][0-9].csv"
    election_results_master = "goodparty_ddhq_master.csv"
  }
}

resource "databricks_pipeline" "ddhq_gdrive" {
  name       = "ddhq_gdrive"
  catalog    = databricks_catalog.raw.name
  schema     = databricks_schema.raw_source["ddhq"].name
  channel    = "CURRENT"
  serverless = true

  ingestion_definition {
    connection_name = "ddhq_gcp_gdrive_ingestion"
    source_type     = "GOOGLE_DRIVE"

    dynamic "objects" {
      for_each = local.ddhq_gdrive_tables
      content {
        table {
          destination_catalog = databricks_catalog.raw.name
          destination_schema  = databricks_schema.raw_source["ddhq"].name
          destination_table   = objects.key

          connector_options {
            gdrive_options {
              entity_type = "FILE"
              url         = local.ddhq_gdrive_folder_url

              # Every column lands as a string, as Airbyte delivered them; the
              # dbt staging models do the casting.
              file_ingestion_options {
                format                = "CSV"
                infer_column_types    = false
                schema_evolution_mode = "ADD_NEW_COLUMNS"
                rescued_data_column   = "_rescued_data"
                format_options = {
                  header = "true"
                }

                file_filters {
                  path_filter = objects.value
                }
              }
            }
          }
        }
      }
    }
  }

  notification {
    email_recipients = var.data_engineering_contact_emails
    alerts = [
      "on-update-failure",
      "on-update-fatal-failure",
      "on-flow-failure",
    ]
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["ddhq"].application_id
  }

  depends_on = [
    databricks_grant.ddhq_gdrive_connection,
    databricks_grant.ddhq_gdrive_connection_github_action,
    databricks_access_control_rule_set.raw_source_loader,
    databricks_grants.metastore,
  ]
}

resource "databricks_permissions" "ddhq_gdrive_pipeline" {
  pipeline_id = databricks_pipeline.ddhq_gdrive.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }

  access_control {
    service_principal_name = databricks_service_principal.raw_source_loader["ddhq"].application_id
    permission_level       = "CAN_RUN"
  }
}

resource "databricks_job" "ddhq_gdrive" {
  name                = "ddhq_gdrive job"
  max_concurrent_runs = 1

  queue {
    enabled = true
  }

  schedule {
    quartz_cron_expression = "0 0 11,23 * * ?"
    timezone_id            = "UTC"
    pause_status           = "UNPAUSED"
  }

  email_notifications {
    on_failure                = var.data_engineering_contact_emails
    no_alert_for_skipped_runs = true
  }

  task {
    task_key = "ddhq_gdrive"
    pipeline_task {
      pipeline_id  = databricks_pipeline.ddhq_gdrive.id
      full_refresh = false
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["ddhq"].application_id
  }

  depends_on = [databricks_access_control_rule_set.raw_source_loader]
}

resource "databricks_permissions" "ddhq_gdrive_job" {
  job_id = databricks_job.ddhq_gdrive.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }
}
