# =============================================================================
# Model promotion and ownership of the scored models
# =============================================================================
# The scorers in gp-data-platform load 12 registered models from
# model_predictions. This file owns those models and the job that promotes new
# versions of them, so an update reaches prod through a reviewed change to
# ml/models.yaml there rather than through a person registering a model.
#
# Ownership is the control: a model's owner can add versions and move its aliases
# whatever the schema grants.

locals {
  # Spelled out rather than read from the other repo: Terraform cannot read it, and
  # a name that drifted from ml/models.yaml should fail loudly here, not silently
  # lock a model nothing scores with.
  scored_models = [
    "voter_turnout_model_midterm",
    "voter_turnout_model_even_year_local",
    "voter_turnout_model_even_year_primary",
    "voter_turnout_model_off_year_local_lag2",
    "voter_turnout_model_presidential_lag3",
    "stateleg_ind_voted",
    "stateleg_ind_2plusmajorparty_voted",
    "viabilitywithopponentdata",
    "viabilitywithoutopenseat",
    "viabilitynoincumbency",
    "viabilitynoopponentdata",
    "viabilitynocandidatedatahs",
  ]
}

# Only the owner moves. Every other argument is unset so the plan cannot propose a
# replacement: name, catalog and schema force one, and storage_location forces one
# too. A replacement here would take all of a model's versions with it.
import {
  for_each = toset(local.scored_models)
  to       = databricks_registered_model.scored[each.value]
  id       = "${databricks_catalog.main.name}.${databricks_schema.model_predictions.name}.${each.value}"
}

resource "databricks_registered_model" "scored" {
  for_each = toset(local.scored_models)

  name         = each.value
  catalog_name = databricks_catalog.main.name
  schema_name  = databricks_schema.model_predictions.name

  owner = databricks_group.role_transformer.display_name

  lifecycle {
    prevent_destroy = true
  }
}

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
    databricks_registered_model.scored,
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
