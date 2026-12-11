# =============================================================================
# HubSpot ingestion (Lakeflow Connect)
# =============================================================================
# The pipeline runs as sp_hubspot_loader, so raw.hubspot has one writer. Lakeflow
# makes the run-as identity the owner of the tables it publishes, from the next
# update on.
#
# The `hubspot_lakeflow` connection was made in the UI, because the connector
# authenticates with an OAuth app and the sign-in is a person's, so Terraform
# grants on the connection rather than managing it. Singular grants because
# databricks_grants rejects privileges on a connection:
# databricks/terraform-provider-databricks#5398. github-action deploys the
# pipeline, which references the connection.
resource "databricks_grant" "hubspot_lakeflow_connection" {
  foreign_connection = "hubspot_lakeflow"
  principal          = databricks_service_principal.raw_source_loader["hubspot"].application_id
  privileges         = ["USE_CONNECTION"]

  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}

resource "databricks_grant" "hubspot_lakeflow_connection_github_action" {
  foreign_connection = "hubspot_lakeflow"
  principal          = data.databricks_service_principal.github_action.application_id
  privileges         = ["USE_CONNECTION"]
}

locals {
  hubspot_lakeflow_tables = [
    "contacts",
    "companies",
    "owners",
    "calls",
    "emails",
    "meetings",
    "notes",
    "tasks",
  ]
}

# Made in the UI, where it ran as the person who set it up.
import {
  to = databricks_pipeline.hubspot_lakeflow
  id = "1d1d4c94-5ddc-4726-9355-8df3c93f9ccc"
}

resource "databricks_pipeline" "hubspot_lakeflow" {
  name    = "hubspot_lakeflow"
  catalog = databricks_catalog.raw.name
  schema  = databricks_schema.raw_source["hubspot"].name
  channel = "CURRENT"

  ingestion_definition {
    connection_name = "hubspot_lakeflow"
    source_type     = "HUBSPOT"

    dynamic "objects" {
      for_each = local.hubspot_lakeflow_tables
      content {
        table {
          source_schema       = "default"
          source_table        = objects.value
          destination_catalog = databricks_catalog.raw.name
          destination_schema  = databricks_schema.raw_source["hubspot"].name
        }
      }
    }
  }

  dynamic "notification" {
    for_each = var.databricks_failure_emails_enabled ? [1] : []
    content {
      email_recipients = var.data_engineering_contact_emails
      alerts = [
        "on-update-failure",
        "on-update-fatal-failure",
        "on-flow-failure",
      ]
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["hubspot"].application_id
  }

  depends_on = [
    databricks_grant.hubspot_lakeflow_connection,
    databricks_grant.hubspot_lakeflow_connection_github_action,
    databricks_access_control_rule_set.raw_source_loader,
    databricks_grants.metastore,
  ]
}

# Authoritative for the pipeline's ACL. The owner moves from the person who made
# it in the UI to github-action, which deploys it; workspace admins manage every
# pipeline already. The job runs as the loader, so the loader can start it.
resource "databricks_permissions" "hubspot_lakeflow_pipeline" {
  pipeline_id = databricks_pipeline.hubspot_lakeflow.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }

  access_control {
    service_principal_name = databricks_service_principal.raw_source_loader["hubspot"].application_id
    permission_level       = "CAN_RUN"
  }
}

# Made in the UI, where it ran as the person who set it up.
import {
  to = databricks_job.hubspot_lakeflow
  id = "954461811333859"
}

resource "databricks_job" "hubspot_lakeflow" {
  name                = "hubspot_lakeflow job"
  max_concurrent_runs = 1

  queue {
    enabled = true
  }

  schedule {
    quartz_cron_expression = "0 0 11,23 * * ?"
    timezone_id            = "UTC"
    pause_status           = "UNPAUSED"
  }

  dynamic "email_notifications" {
    for_each = var.databricks_failure_emails_enabled ? [1] : []
    content {
      on_failure                = var.data_engineering_contact_emails
      no_alert_for_skipped_runs = true
    }
  }

  task {
    task_key = "hubspot_lakeflow"
    pipeline_task {
      pipeline_id  = databricks_pipeline.hubspot_lakeflow.id
      full_refresh = false
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["hubspot"].application_id
  }

  depends_on = [databricks_access_control_rule_set.raw_source_loader]
}

# Authoritative for the job's ACL, so the job belongs to github-action rather
# than the person who made it. It runs as the loader regardless of its owner.
resource "databricks_permissions" "hubspot_lakeflow_job" {
  job_id = databricks_job.hubspot_lakeflow.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }
}
