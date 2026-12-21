# =============================================================================
# TechSpeed ingestion (Lakeflow Connect, Google Drive)
# =============================================================================
# The `techspeed_gcp_gdrive_ingestion` connection was made in the UI and stays
# out of Terraform: it holds a Google service account credential. Singular
# grants because databricks_grants rejects privileges on a connection:
# databricks/terraform-provider-databricks#5398.
resource "databricks_grant" "techspeed_gdrive_connection" {
  foreign_connection = "techspeed_gcp_gdrive_ingestion"
  principal          = databricks_service_principal.lakeflow.application_id
  privileges         = ["USE_CONNECTION"]

  depends_on = [databricks_mws_permission_assignment.lakeflow]
}

resource "databricks_grant" "techspeed_gdrive_connection_github_action" {
  foreign_connection = "techspeed_gcp_gdrive_ingestion"
  principal          = data.databricks_service_principal.github_action.application_id
  privileges         = ["USE_CONNECTION"]
}

locals {
  techspeed_gdrive_folder_url = "https://drive.google.com/drive/folders/1G1qL_l4mgrMSqfdOys9KVOuqygntaxcT"

  # The November 2026 deliveries are the only connector-verified safe subset;
  # the broader glob also reads legacy Sheets with schema drift and silent state
  # loss. Widen this only after the release gates are live.
  techspeed_gdrive_path_filter = "candidates_202611*_clean_utf8_nobom"
}

resource "databricks_pipeline" "techspeed_gdrive" {
  name       = "techspeed_gdrive"
  catalog    = databricks_catalog.raw.name
  schema     = databricks_schema.raw_source["techspeed"].name
  channel    = "CURRENT"
  serverless = true

  ingestion_definition {
    connection_name = "techspeed_gcp_gdrive_ingestion"
    source_type     = "GOOGLE_DRIVE"

    objects {
      table {
        destination_catalog = databricks_catalog.raw.name
        destination_schema  = databricks_schema.raw_source["techspeed"].name
        destination_table   = "candidates"
        # Databricks returns an empty table_configuration on every table
        # object; declared empty, so a plan does not try to remove it.
        table_configuration {}

        connector_options {
          gdrive_options {
            entity_type = "FILE"
            url         = local.techspeed_gdrive_folder_url

            file_ingestion_options {
              format             = "EXCEL"
              infer_column_types = false
              # The only mode the connector accepts for EXCEL.
              schema_evolution_mode = "NONE"
              rescued_data_column   = "_rescued_data"
              # No schema_hints: forcing strings turned numeric phones into
              # scientific notation and still dropped case-mismatched state
              # values. No dataAddress because each delivery Sheet has a
              # date-specific tab name; the first-run preflight must enforce
              # one tab per candidate Sheet before release.
              format_options = {
                headerRows = "1"
              }

              file_filters {
                path_filter = local.techspeed_gdrive_path_filter
              }
            }
          }
        }
      }
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.lakeflow.application_id
  }

  depends_on = [
    databricks_grant.techspeed_gdrive_connection,
    databricks_grant.techspeed_gdrive_connection_github_action,
    databricks_group_member.lakeflow_in_raw_source_ingestor["techspeed"],
    databricks_access_control_rule_set.lakeflow,
    databricks_grants.metastore,
  ]
}

resource "databricks_permissions" "techspeed_gdrive_pipeline" {
  pipeline_id = databricks_pipeline.techspeed_gdrive.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }

  access_control {
    service_principal_name = databricks_service_principal.lakeflow.application_id
    permission_level       = "CAN_RUN"
  }
}

resource "databricks_job" "techspeed_gdrive" {
  name                = "techspeed_gdrive job"
  max_concurrent_runs = 1

  queue {
    enabled = true
  }

  schedule {
    quartz_cron_expression = "0 0 11,23 * * ?"
    timezone_id            = "UTC"
    # Release hold: keep paused, and do not start this job or pipeline
    # manually, until the independent header/tab/file preflight, dbt validation
    # and quarantine, phone normalization, ZIP contract and history gates pass.
    # Widen the filter before deliveries after November 2026 recur.
    pause_status = "PAUSED"
  }

  task {
    task_key = "techspeed_gdrive"
    pipeline_task {
      pipeline_id  = databricks_pipeline.techspeed_gdrive.id
      full_refresh = false
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.lakeflow.application_id
  }

  depends_on = [databricks_access_control_rule_set.lakeflow]
}

resource "databricks_permissions" "techspeed_gdrive_job" {
  job_id = databricks_job.techspeed_gdrive.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }

  access_control {
    service_principal_name = databricks_service_principal.lakeflow.application_id
    permission_level       = "CAN_MANAGE_RUN"
  }
}
