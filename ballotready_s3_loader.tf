# =============================================================================
# BallotReady S3 loader
# =============================================================================
# A weekly job that runs one COPY INTO per stream as sp_ballotready_loader, landing
# raw.ballotready.{candidacies_v3,office_holders_v3,recruitment_v1}. The SQL lives in
# sql/ and is uploaded as workspace files. The read path it depends on is in
# ballotready_s3_storage.tf.
#
# The file lives outside /Shared: /Shared grants `users` CAN_MANAGE directly, so a file
# there would let any workspace user edit SQL that runs as the loader, and the loader
# holds READ_FILES on the bucket and owns raw.ballotready. A new top-level directory
# inherits only admins from the workspace root.
#
# Three tasks rather than one, so a vendor column change in one stream fails that stream
# alone and the run page says which one broke.
#
# Created UNPAUSED: the Deploy that creates it is the owner's go, and a pause left in
# Terraform would be silently re-paused by the next Deploy after any UI unpause. Loading
# before the cutover is harmless because nothing reads landing yet.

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

# CAN_READ is all a sql_task needs. The deploy identity is not granted here: the SP rule
# set from raw_sources.tf already gives github-action manager and user on this SP.
resource "databricks_permissions" "ballotready_load_file" {
  for_each = databricks_workspace_file.ballotready_load

  workspace_file_path = each.value.path

  access_control {
    service_principal_name = databricks_service_principal.raw_source_loader["ballotready"].application_id
    permission_level       = "CAN_READ"
  }

  depends_on = [databricks_access_control_rule_set.raw_source_loader]
}

resource "databricks_job" "ballotready_load" {
  name                = "ballotready-s3-load"
  max_concurrent_runs = 1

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

  schedule {
    # Monday 10:00 UTC, about 58 minutes after the latest observed candidacies arrival
    # (09:01 to 09:02) and clear of the 00:00Z and 00:02Z jobs.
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

  depends_on = [databricks_permissions.ballotready_load_file]
}
