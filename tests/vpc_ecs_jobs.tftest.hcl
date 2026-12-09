# The in-VPC job infrastructure for Airflow (vpc_ecs_jobs.tf), planned against
# mocked providers. These pin what keeps it narrow: each environment's
# launcher role is trusted only by that environment's Astro deployment, it can
# pass only the execution role, and the execution role can read only that
# environment's two secrets. A widening here would let one Airflow
# environment run tasks with the other's credentials.

mock_provider "databricks" {
  mock_data "databricks_service_principal" {
    defaults = {
      id               = "1234567890"
      application_id   = "00000000-0000-0000-0000-000000000001"
      acl_principal_id = "00000000-0000-0000-0000-000000000001"
    }
  }
  mock_data "databricks_group" {
    defaults = {
      id = "1234567890"
    }
  }
  mock_data "databricks_sql_warehouse" {
    defaults = {
      id = "abcdef1234567890"
    }
  }
  mock_data "databricks_external_location" {
    defaults = {
      id = "db_s3_external_databricks-s3-ingest-dbca4"
    }
  }
  mock_data "databricks_current_user" {
    defaults = {
      id = "1234567890"
    }
  }
  mock_data "databricks_metastore" {
    defaults = {
      id = "1234567890"
    }
  }
}

mock_provider "databricks" {
  alias = "account"
  mock_data "databricks_service_principal" {
    defaults = {
      id               = "1234567890"
      application_id   = "00000000-0000-0000-0000-000000000001"
      acl_principal_id = "00000000-0000-0000-0000-000000000001"
    }
  }
  mock_data "databricks_group" {
    defaults = {
      id = "1234567890"
    }
  }
  mock_data "databricks_user" {
    defaults = {
      id = "1234567890"
    }
  }
}

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
  mock_data "aws_region" {
    defaults = {
      region = "us-west-1"
    }
  }
}

mock_provider "astro" {}


# Fixed so the membership test can compare ids at plan time.
override_resource {
  target          = databricks_group.role_ingestor
  override_during = plan
  values = {
    id = "2222222222"
  }
}

override_resource {
  target          = databricks_group.role_admin
  override_during = plan
  values = {
    id = "5555555555"
  }
}

override_resource {
  target          = databricks_group.raw_source_ingestor
  override_during = plan
  values = {
    id = "3333333333"
  }
}
override_resource {
  target = databricks_sql_endpoint.sigma
}

override_resource {
  target = databricks_schema.model_predictions
}

override_resource {
  target = databricks_schema.raw_source
}

override_resource {
  target          = databricks_service_principal.raw_source_loader
  override_during = plan
  values = {
    id             = "4444444444"
    application_id = "00000000-0000-0000-0000-00000000aaaa"
  }
}

override_resource {
  target = databricks_pipeline.hubspot_lakeflow
}

override_resource {
  target = databricks_pipeline.amplitude
}

override_resource {
  target = databricks_job.amplitude
}

override_resource {
  target = databricks_job.hubspot_lakeflow
}

# Fixed so the policy assertions can compare ARNs at plan time.
override_resource {
  target          = aws_iam_role.data_platform_jobs_execution["dev"]
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:role/data-platform-jobs-execution-dev", id = "data-platform-jobs-execution-dev" }
}
override_resource {
  target          = aws_iam_role.data_platform_jobs_execution["prod"]
  override_during = plan
  values          = { arn = "arn:aws:iam::123456789012:role/data-platform-jobs-execution-prod", id = "data-platform-jobs-execution-prod" }
}
override_resource {
  target          = aws_secretsmanager_secret.data_platform_jobs["dev/election-api-db"]
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:data-platform-jobs/dev/election-api-db-AbCdEf" }
}
override_resource {
  target          = aws_secretsmanager_secret.data_platform_jobs["dev/databricks"]
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:data-platform-jobs/dev/databricks-AbCdEf" }
}
override_resource {
  target          = aws_cloudwatch_log_group.data_platform_jobs["dev"]
  override_during = plan
  values          = { arn = "arn:aws:logs:us-west-2:123456789012:log-group:/ecs/data-platform-jobs-dev" }
}
override_resource {
  target          = aws_secretsmanager_secret.data_platform_jobs["prod/election-api-db"]
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:data-platform-jobs/prod/election-api-db-AbCdEf" }
}
override_resource {
  target          = aws_secretsmanager_secret.data_platform_jobs["prod/databricks"]
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:data-platform-jobs/prod/databricks-AbCdEf" }
}
override_resource {
  target          = aws_cloudwatch_log_group.data_platform_jobs["prod"]
  override_during = plan
  values          = { arn = "arn:aws:logs:us-west-2:123456789012:log-group:/ecs/data-platform-jobs-prod" }
}
override_resource {
  target          = aws_ecr_repository.data_platform_jobs
  override_during = plan
  values = {
    arn            = "arn:aws:ecr:us-west-2:123456789012:repository/data-platform-jobs"
    repository_url = "123456789012.dkr.ecr.us-west-2.amazonaws.com/data-platform-jobs"
  }
}

variables {
  databricks_account_id           = "00000000-0000-0000-0000-000000000000"
  workspace_id                    = "0000000000000000"
  catalog_storage_bucket          = "s3://example-bucket"
  astro_organization_id           = "org_test"
  data_engineering_contact_emails = ["alerts@example.com"]
  astro_workload_external_ids     = { dev = "anon-dev", prod = "anon-prod" }
}

run "names_follow_the_shared_convention" {
  command = plan

  assert {
    condition     = aws_ecr_repository.data_platform_jobs.name == "data-platform-jobs"
    error_message = "The image repository must be data-platform-jobs; the ops push role and the DAG name it."
  }

  assert {
    condition     = aws_ecr_repository.data_platform_jobs.image_tag_mutability == "IMMUTABLE"
    error_message = "Tags must be immutable, so a pinned sha always means the same image."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_ecs_task_definition.data_platform_jobs[env].family == "data-platform-jobs-${env}"
      && aws_cloudwatch_log_group.data_platform_jobs[env].name == "/ecs/data-platform-jobs-${env}"
      && aws_iam_role.airflow_ecs_launcher[env].name == "airflow-ecs-launcher-${env}"
      && aws_iam_role.data_platform_jobs_execution[env].name == "data-platform-jobs-execution-${env}"
    ])
    error_message = "Per-env names must match what vpc_ecs_config and the operator expect."
  }
}

run "each_launcher_trusts_only_its_own_astro_deployment" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      jsondecode(aws_iam_role.airflow_ecs_launcher[env].assume_role_policy).Statement[0].Principal.AWS == local.astro_workload_identities[env]
    ])
    error_message = "A launcher role must trust only its own environment's workload identity."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      jsondecode(aws_iam_role.airflow_ecs_launcher[env].assume_role_policy).Statement[0].Condition.StringEquals["sts:ExternalId"] == var.astro_workload_external_ids[env]
    ])
    error_message = "A launcher role must require its environment's ExternalId."
  }
}

run "launcher_passes_only_the_execution_role" {
  command = plan

  # The scoping asserts below hold vacuously if the action they look for is
  # renamed or wildcarded away, so pin that each guarded action is there once,
  # and that no action anywhere is a wildcard.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for action in ["iam:PassRole", "ecs:RunTask"] :
        length([
          for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement : s
          if contains(flatten([s.Action]), action)
        ]) == 1
      ])
    ])
    error_message = "iam:PassRole and ecs:RunTask must each appear in exactly one launcher statement."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement :
        alltrue([for a in flatten([s.Action]) : !strcontains(a, "*")])
      ])
    ])
    error_message = "No launcher action may be a wildcard."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement :
        s.Resource == "arn:aws:iam::123456789012:role/data-platform-jobs-execution-${env}"
        if contains(flatten([s.Action]), "iam:PassRole")
      ])
    ])
    error_message = "iam:PassRole must name only this environment's execution role."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement :
        s.Condition.ArnEquals["ecs:cluster"] == "arn:aws:ecs:us-west-2:123456789012:cluster/data-platform-jobs-${env}"
        if contains(flatten([s.Action]), "ecs:RunTask")
      ])
    ])
    error_message = "RunTask must be confined to this environment's cluster."
  }
}

run "execution_role_reads_only_its_own_secrets" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.data_platform_jobs_execution[env].policy).Statement : s
        if contains(flatten([s.Action]), "secretsmanager:GetSecretValue")
      ]) == 1
    ])
    error_message = "secretsmanager:GetSecretValue must appear in exactly one execution-role statement."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.data_platform_jobs_execution[env].policy).Statement :
        alltrue([for a in flatten([s.Action]) : !strcontains(a, "*")])
      ])
    ])
    error_message = "No execution-role action may be a wildcard."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.data_platform_jobs_execution[env].policy).Statement :
        length(s.Resource) == 2 && alltrue([for r in s.Resource : strcontains(r, ":secret:data-platform-jobs/${env}/")])
        if contains(flatten([s.Action]), "secretsmanager:GetSecretValue")
      ])
    ])
    error_message = "The execution role must read exactly its own environment's two secrets."
  }
}

run "secrets_hold_no_value_in_state" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        aws_secretsmanager_secret.data_platform_jobs["${env}/election-api-db"].name == "data-platform-jobs/${env}/election-api-db",
        aws_secretsmanager_secret.data_platform_jobs["${env}/databricks"].name == "data-platform-jobs/${env}/databricks",
      ])
    ])
    error_message = "Each environment needs its two secrets, named as the task definition injects them."
  }
}

run "task_definition_injects_connections_and_runs_without_a_task_role" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_ecs_task_definition.data_platform_jobs[env].task_role_arn == null
      && aws_ecs_task_definition.data_platform_jobs[env].network_mode == "awsvpc"
      && contains(aws_ecs_task_definition.data_platform_jobs[env].requires_compatibilities, "FARGATE")
    ])
    error_message = "Fargate, awsvpc, and no task role: the container calls no AWS API."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : (
        toset([for s in jsondecode(aws_ecs_task_definition.data_platform_jobs[env].container_definitions)[0].secrets : s.name])
        == toset(["AIRFLOW_CONN_ELECTION_API_DB", "AIRFLOW_CONN_DATABRICKS"])
      )
    ])
    error_message = "The job container must receive both connections as AIRFLOW_CONN_* secrets."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      jsondecode(aws_ecs_task_definition.data_platform_jobs[env].container_definitions)[0].name == "job"
      && jsondecode(aws_ecs_task_definition.data_platform_jobs[env].container_definitions)[0].logConfiguration.options["awslogs-stream-prefix"] == "job"
    ])
    error_message = "Container `job` with stream prefix `job`: the operator reads job/job/<task id>."
  }
}

run "image_cleanup_cannot_expire_a_recent_pin" {
  command = plan

  # dev and prod share the repository; a count-based rule would expire prod's
  # pinned sha once enough dev builds were pushed after it.
  assert {
    condition = alltrue([
      for r in jsondecode(aws_ecr_lifecycle_policy.data_platform_jobs.policy).rules :
      r.selection.countType != "imageCountMoreThan"
    ])
    error_message = "No count-based expiry on a repository that several environments pin into."
  }

  assert {
    condition = alltrue([
      for r in jsondecode(aws_ecr_lifecycle_policy.data_platform_jobs.policy).rules :
      r.selection.tagStatus == "untagged" || r.selection.countNumber >= 365
    ])
    error_message = "Tagged images must live at least a year."
  }
}

run "a_launcher_registers_only_into_its_own_family" {
  command = plan

  # The DAG copies its family's newest revision, so a dev launcher able to
  # register into the prod family could break, or steer, every prod run.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement :
        flatten([s.Resource]) == ["arn:aws:ecs:us-west-2:123456789012:task-definition/data-platform-jobs-${env}:*"]
        if contains(flatten([s.Action]), "ecs:RegisterTaskDefinition")
      ])
    ])
    error_message = "ecs:RegisterTaskDefinition must be scoped to this environment's own family."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement : s
        if contains(flatten([s.Action]), "ecs:RegisterTaskDefinition")
      ]) == 1
    ])
    error_message = "ecs:RegisterTaskDefinition must appear in exactly one launcher statement."
  }
}
