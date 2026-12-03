# =============================================================================
# Amplitude ingestion (Lakeflow Connect community connector)
# =============================================================================
# The pipeline runs as sp_amplitude_loader, so raw.amplitude has one writer.
# Lakeflow makes the run-as identity the owner of the tables it publishes, from
# the next update on.
#
# The pipeline and job were made in the UI and are imported. The connection
# `amplitude-goodparty-org` holds the Amplitude API keys, so it stays outside
# Terraform and is only granted on here. Singular grants because
# databricks_grants rejects privileges on a connection:
# databricks/terraform-provider-databricks#5398. github-action deploys the
# pipeline, which references the connection.
# A community-connector pipeline fails analysis without MANAGE on the
# connection; USE_CONNECTION alone is not enough.
resource "databricks_grant" "amplitude_connection" {
  foreign_connection = "amplitude-goodparty-org"
  principal          = databricks_service_principal.raw_source_loader["amplitude"].application_id
  privileges         = ["USE_CONNECTION", "MANAGE"]

  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}

resource "databricks_grant" "amplitude_connection_github_action" {
  foreign_connection = "amplitude-goodparty-org"
  principal          = data.databricks_service_principal.github_action.application_id
  privileges         = ["USE_CONNECTION"]
}

locals {
  amplitude_wheelhouse = "https://raw.githubusercontent.com/hhkarimi/lakeflow-community-connectors/ce746dd0191966a6471698d0a9ee068b4f3c428c/wheelhouse"

  amplitude_tables = [
    "annotations",
    "active_users_counts",
    "average_session_length",
    "cohorts",
    "events",
    "events_list",
  ]
}

import {
  to = databricks_pipeline.amplitude
  id = "d5ed22d3-d10d-469a-aa75-210aafe826c5"
}

resource "databricks_pipeline" "amplitude" {
  name       = "Amplitude"
  catalog    = databricks_catalog.raw.name
  schema     = databricks_schema.raw_source["amplitude"].name
  channel    = "PREVIEW"
  serverless = true

  configuration = {
    "pipelines.managedIngestion.registerPythonDataSource" = "true"
  }

  # Installed from a pinned commit of the connector repo, so a version change is
  # a PR here. The connector is patched to stream the Export API instead of
  # loading it into memory, until databrickslabs/lakeflow-community-connectors#325
  # is released. The framework wheel is listed first: it is not on PyPI, and the
  # wheels install in order. Plain URLs: the `name @ url` form fails to install.
  environment {
    dependencies = [
      "${local.amplitude_wheelhouse}/_framework/lakeflow_community_connectors-0.1.0-py3-none-any.whl",
      "${local.amplitude_wheelhouse}/amplitude/lakeflow_community_connectors_amplitude-0.1.1-py3-none-any.whl",
    ]
  }

  ingestion_definition {
    connection_name = "amplitude-goodparty-org"
    source_type     = "COMMUNITY"

    dynamic "objects" {
      for_each = local.amplitude_tables
      content {
        table {
          source_schema       = "default"
          source_table        = objects.value
          destination_catalog = databricks_catalog.raw.name
          destination_schema  = databricks_schema.raw_source["amplitude"].name
        }
      }
    }
  }

  notification {
    email_recipients = var.data_engineering_contact_emails
    alerts           = ["on-update-fatal-failure"]
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["amplitude"].application_id
  }

  depends_on = [
    databricks_grant.amplitude_connection,
    databricks_grant.amplitude_connection_github_action,
    databricks_access_control_rule_set.raw_source_loader,
    databricks_grants.metastore,
  ]
}

import {
  to = databricks_job.amplitude
  id = "446074666866190"
}

resource "databricks_job" "amplitude" {
  name                = "Amplitude Ingestion"
  max_concurrent_runs = 1

  trigger {
    pause_status = "UNPAUSED"
    periodic {
      interval = 1
      unit     = "DAYS"
    }
  }

  task {
    task_key = "pipeline-task-d5ed22d3-d10d-469a-aa75-210aafe826c5"
    pipeline_task {
      pipeline_id = databricks_pipeline.amplitude.id
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["amplitude"].application_id
  }

  depends_on = [databricks_access_control_rule_set.raw_source_loader]
}

# Authoritative for the pipeline's ACL. The owner moves from the person who made
# it in the UI to github-action, which deploys it; workspace admins manage every
# pipeline already. The job runs as the loader, so the loader can start it.
resource "databricks_permissions" "amplitude_pipeline" {
  pipeline_id = databricks_pipeline.amplitude.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }

  access_control {
    service_principal_name = databricks_service_principal.raw_source_loader["amplitude"].application_id
    permission_level       = "CAN_RUN"
  }
}

# Authoritative for the job's ACL, so the job belongs to github-action rather
# than the person who made it. It runs as the loader regardless of its owner.
resource "databricks_permissions" "amplitude_job" {
  job_id = databricks_job.amplitude.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }
}
