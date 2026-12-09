# =============================================================================
# Model promotion job
# =============================================================================
# Runs gp-data-platform's ml/promote_models.py as sp_ml_promoter, so a new model
# version reaches prod from a reviewed change to ml/models.yaml rather than from a
# person registering one. The 12 scored models' owner is moved to transformer by
# hand once, and that ownership is what controls a model.

# Started by hand, with no trigger: a model changes a few times a year, and only
# code merged to main runs. The run_as principal carries no ordering past its
# creation in the account, so the job also waits for the workspace assignment.
resource "databricks_job" "promote_models" {
  name                = "Promote ML models"
  max_concurrent_runs = 1

  email_notifications {
    on_failure = var.data_engineering_contact_emails
  }

  # The safety of running with transformer's rights rests on this branch: only
  # merged, reviewed code runs, so gp-data-platform's main must stay protected.
  git_source {
    url      = "https://github.com/thegoodparty/gp-data-platform"
    provider = "gitHub"
    branch   = "main"
  }

  environment {
    environment_key = "default"

    spec {
      # Version 5 preinstalls databricks-agents, which the mlflow databricks extra
      # requires: version 4 would install it, and its pandas and numpy, per run.
      environment_version = "5"
      dependencies = [
        "mlflow-skinny[databricks]==3.18.1",
        "pyyaml==6.0.4",
      ]
    }
  }

  task {
    task_key        = "promote"
    environment_key = "default"

    spark_python_task {
      python_file = "ml/promote_models.py"
      source      = "GIT"
    }
  }

  run_as {
    service_principal_name = databricks_service_principal.ml_promoter.application_id
  }

  depends_on = [
    databricks_mws_permission_assignment.ml_promoter,
    databricks_access_control_rule_set.ml_promoter,
    databricks_grant.model_predictions_transformer_create_model,
    databricks_grant.sandbox_transformer,
  ]
}

# Belongs to the principal that deploys it, not to a person. Data engineers may
# start it; the job still runs as the promoter.
resource "databricks_permissions" "promote_models_job" {
  job_id = databricks_job.promote_models.id

  access_control {
    service_principal_name = data.databricks_service_principal.github_action.application_id
    permission_level       = "IS_OWNER"
  }

  access_control {
    group_name       = data.databricks_group.data_engineers.display_name
    permission_level = "CAN_MANAGE_RUN"
  }

  depends_on = [databricks_mws_permission_assignment.ml_promoter]
}
