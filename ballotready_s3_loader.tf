# BallotReady's weekly S3 loader: one task per stream, each running a .sql file that
# creates its landing table and then COPY INTOs, as sp_ballotready_loader.
#
# The SQL lives outside /Shared, which grants `users` CAN_MANAGE directly, so any
# workspace user could otherwise edit SQL that runs as the loader.

locals {
  ballotready_streams = ["candidacies_v3", "office_holders_v3", "recruitment_v1"]
}

resource "databricks_directory" "ballotready" {
  path = "/data-platform"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_workspace_file" "ballotready_load" {
  for_each = toset(local.ballotready_streams)

  source = "${path.module}/sql/${each.key}.sql"
  path   = "${databricks_directory.ballotready.path}/ballotready_${each.key}.sql"
}

resource "databricks_permissions" "ballotready_load_file" {
  for_each = databricks_workspace_file.ballotready_load

  workspace_file_path = each.value.path

  access_control {
    service_principal_name = databricks_service_principal.raw_source_loader["ballotready"].application_id
    permission_level       = "CAN_READ"
  }

  # Referencing the SP orders this after its creation, not after its workspace
  # assignment, which a first apply on a new workspace also creates.
  depends_on = [
    databricks_mws_permission_assignment.raw_source_loader,
    databricks_access_control_rule_set.raw_source_loader,
  ]
}

resource "databricks_job" "ballotready_load" {
  name                = "ballotready-s3-load"
  max_concurrent_runs = 1

  # One task per stream, so a vendor column change fails that stream alone.
  dynamic "task" {
    for_each = databricks_workspace_file.ballotready_load

    content {
      task_key = task.key

      sql_task {
        warehouse_id = data.databricks_sql_warehouse.starter.id

        file {
          source = "WORKSPACE"
          path   = task.value.path
        }
      }
    }
  }

  # UNPAUSED: a pause in Terraform is drift against any UI unpause, and the next
  # Deploy would silently stop the weekly load.
  schedule {
    quartz_cron_expression = "0 0 10 ? * MON"
    timezone_id            = "UTC"
    pause_status           = "UNPAUSED"
  }

  run_as {
    service_principal_name = databricks_service_principal.raw_source_loader["ballotready"].application_id
  }

  email_notifications {
    on_failure = var.gp_api_cdc_notification_emails
  }

  # run_as names the SP, so the job needs the same workspace-assignment edge.
  depends_on = [
    databricks_permissions.ballotready_load_file,
    databricks_mws_permission_assignment.raw_source_loader,
  ]
}
