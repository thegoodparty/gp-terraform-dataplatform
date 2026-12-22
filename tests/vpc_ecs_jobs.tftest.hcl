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
  mock_data "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:GP_API_MOCK-AbCdEf"
    }
  }
  mock_data "aws_security_group" {
    defaults = {
      id = "sg-0000000000jobs"
    }
  }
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

mock_provider "archive" {}


# Fixed so the membership test can compare ids at plan time.
override_resource {
  target          = databricks_group.role_ingestor
  override_during = plan
  values = {
    id = "2222222222"
  }
}

override_resource {
  target          = databricks_group.staff
  override_during = plan
  values = {
    id               = "3333333333"
    acl_principal_id = "groups/staff"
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
override_data {
  target = data.aws_secretsmanager_secret.gp_api["dev"]
  values = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:GP_API_DEV-AbCdEf" }
}
override_resource {
  target          = aws_secretsmanager_secret.data_platform_jobs["dev"]
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:data-platform-jobs/dev/databricks-AbCdEf" }
}
override_resource {
  target          = aws_cloudwatch_log_group.data_platform_jobs["dev"]
  override_during = plan
  values          = { arn = "arn:aws:logs:us-west-2:123456789012:log-group:/ecs/data-platform-jobs-dev" }
}
override_data {
  target = data.aws_secretsmanager_secret.gp_api["prod"]
  values = { arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:GP_API_PROD-AbCdEf" }
}
override_resource {
  target          = aws_secretsmanager_secret.data_platform_jobs["prod"]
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

override_resource {
  target          = aws_lambda_function.vpc_ecs_launcher["dev"]
  override_during = plan
  values          = { arn = "arn:aws:lambda:us-west-2:123456789012:function:data-platform-jobs-launcher-dev" }
}
override_resource {
  target          = aws_ecs_task_definition.data_platform_jobs["dev"]
  override_during = plan
  values          = { arn = "arn:aws:ecs:us-west-2:123456789012:task-definition/data-platform-jobs-dev:3" }
}
override_resource {
  target          = aws_cloudwatch_log_group.vpc_ecs_launcher["dev"]
  override_during = plan
  values          = { arn = "arn:aws:logs:us-west-2:123456789012:log-group:/aws/lambda/data-platform-jobs-launcher-dev" }
}
override_data {
  target = data.aws_security_group.data_platform_jobs["dev"]
  values = { id = "sg-jobs-dev" }
}
override_resource {
  target          = aws_lambda_function.vpc_ecs_launcher["prod"]
  override_during = plan
  values          = { arn = "arn:aws:lambda:us-west-2:123456789012:function:data-platform-jobs-launcher-prod" }
}
override_resource {
  target          = aws_ecs_task_definition.data_platform_jobs["prod"]
  override_during = plan
  values          = { arn = "arn:aws:ecs:us-west-2:123456789012:task-definition/data-platform-jobs-prod:3" }
}
override_resource {
  target          = aws_cloudwatch_log_group.vpc_ecs_launcher["prod"]
  override_during = plan
  values          = { arn = "arn:aws:logs:us-west-2:123456789012:log-group:/aws/lambda/data-platform-jobs-launcher-prod" }
}
override_data {
  target = data.aws_security_group.data_platform_jobs["prod"]
  values = { id = "sg-jobs-prod" }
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

  # Its own environment's Databricks secret and its own GP_API_<ENV>, and
  # nothing else: dev must not read GP_API_PROD.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.data_platform_jobs_execution[env].policy).Statement :
        toset(s.Resource) == toset([
          "arn:aws:secretsmanager:us-west-2:123456789012:secret:data-platform-jobs/${env}/databricks-AbCdEf",
          "arn:aws:secretsmanager:us-west-2:123456789012:secret:GP_API_${upper(env)}-AbCdEf",
        ])
        if contains(flatten([s.Action]), "secretsmanager:GetSecretValue")
      ])
    ])
    error_message = "The execution role must read exactly its own Databricks secret and its own GP_API_<ENV>."
  }
}

run "secrets_hold_no_value_in_state" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_secretsmanager_secret.data_platform_jobs[env].name == "data-platform-jobs/${env}/databricks"
    ])
    error_message = "Each environment needs its Databricks connection secret."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      data.aws_secretsmanager_secret.gp_api[env].name == "GP_API_${upper(env)}"
    ])
    error_message = "The election database URL comes from that environment's own GP_API_<ENV>."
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
      for env in ["dev", "prod"] : (
        one([
          for s in jsondecode(aws_ecs_task_definition.data_platform_jobs[env].container_definitions)[0].secrets : s.valueFrom
          if s.name == "AIRFLOW_CONN_ELECTION_API_DB"
        ]) == "arn:aws:secretsmanager:us-west-2:123456789012:secret:GP_API_${upper(env)}-AbCdEf:ELECTION_DATABASE_URL::"
      )
    ])
    error_message = "AIRFLOW_CONN_ELECTION_API_DB must be the ELECTION_DATABASE_URL key of that environment's GP_API_<ENV>."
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

run "image_cleanup_never_expires_a_pin" {
  command = plan

  # dev and prod share the repository, and a pin can stay unchanged for
  # years; any rule on tagged images would eventually expire a live one.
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
      r.selection.tagStatus == "untagged"
    ])
    error_message = "Only untagged images may expire: any tagged sha may still be an environment's pin."
  }
}

run "astro_cannot_place_tasks_itself" {
  command = plan

  # IAM cannot condition RunTask on subnets or security groups, so the only
  # way to keep dev off prod's network is for Astro to hold no task-starting
  # or task-definition rights at all.
  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement : alltrue([
          for a in flatten([s.Action]) :
          !contains(["ecs:RunTask", "ecs:StartTask", "ecs:RegisterTaskDefinition", "iam:PassRole"], a) && !strcontains(a, "*")
        ])
      ])
    ])
    error_message = "Astro's role must not run or start tasks, register task definitions, pass roles, or use wildcard actions."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : (
        [
          for s in jsondecode(aws_iam_role_policy.airflow_ecs_launcher[env].policy).Statement : s.Resource
          if contains(flatten([s.Action]), "lambda:InvokeFunction")
        ] == ["arn:aws:lambda:us-west-2:123456789012:function:data-platform-jobs-launcher-${env}"]
      )
    ])
    error_message = "Each Astro role may invoke only its own environment's launcher."
  }
}

run "each_launcher_places_tasks_on_its_own_network" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      aws_lambda_function.vpc_ecs_launcher[env].environment[0].variables.CLUSTER == "data-platform-jobs-${env}"
      && aws_lambda_function.vpc_ecs_launcher[env].environment[0].variables.SECURITY_GROUP == "sg-jobs-${env}"
      && aws_lambda_function.vpc_ecs_launcher[env].environment[0].variables.BASE_TASK_DEFINITION == "arn:aws:ecs:us-west-2:123456789012:task-definition/data-platform-jobs-${env}:3"
    ])
    error_message = "A launcher must use its own environment's cluster, security group and Terraform-managed base revision."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      data.aws_security_group.data_platform_jobs[env].name == "data-platform-jobs-${env}"
    ])
    error_message = "A launcher must look up its own environment's jobs security group."
  }
}

run "each_launcher_function_is_confined_to_its_environment" {
  command = plan

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] :
      length([
        for s in jsondecode(aws_iam_role_policy.vpc_ecs_launcher_function[env].policy).Statement : s
        if contains(flatten([s.Action]), "iam:PassRole")
        && flatten([s.Resource]) == ["arn:aws:iam::123456789012:role/data-platform-jobs-execution-${env}"]
      ]) == 1
    ])
    error_message = "A launcher function may pass only its own environment's execution role."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.vpc_ecs_launcher_function[env].policy).Statement :
        s.Condition.ArnEquals["ecs:cluster"] == "arn:aws:ecs:us-west-2:123456789012:cluster/data-platform-jobs-${env}"
        && s.Resource == "arn:aws:ecs:us-west-2:123456789012:task-definition/data-platform-jobs-${env}:*"
        if contains(flatten([s.Action]), "ecs:RunTask")
      ])
      && length([
        for s in jsondecode(aws_iam_role_policy.vpc_ecs_launcher_function[env].policy).Statement : s
        if contains(flatten([s.Action]), "ecs:RunTask")
      ]) == 1
    ])
    error_message = "A launcher function may run only its own family, on its own cluster, in exactly one statement."
  }

  assert {
    condition = alltrue([
      for env in ["dev", "prod"] : alltrue([
        for s in jsondecode(aws_iam_role_policy.vpc_ecs_launcher_function[env].policy).Statement :
        alltrue([for a in flatten([s.Action]) : !strcontains(a, "*")])
      ])
    ])
    error_message = "No launcher-function action may be a wildcard."
  }
}

run "launcher_zip_is_handed_from_plan_to_apply" {
  command = plan

  # The apply job runs on a fresh runner with only the plan artifact. The zip
  # must sit where tf-plan.yaml uploads it, and upload-artifact skips hidden
  # paths, so it cannot be under .terraform/ or any other dot directory.
  assert {
    condition     = data.archive_file.vpc_ecs_launcher.output_path == "${path.module}/build/vpc_ecs_launcher.zip"
    error_message = "The launcher zip must be written to build/vpc_ecs_launcher.zip, the path the plan artifact carries."
  }

  assert {
    condition = !anytrue([
      for part in split("/", trimprefix(data.archive_file.vpc_ecs_launcher.output_path, "${path.module}/")) :
      startswith(part, ".")
    ])
    error_message = "The launcher zip must not be under a hidden directory; upload-artifact would skip it."
  }
}

override_resource {
  target = databricks_entity_tag_assignment.pseudonym_salt_classified
}

override_resource {
  target          = databricks_service_principal.sheriff
  override_during = plan
  values = {
    id               = "5050505050"
    acl_principal_id = "servicePrincipals/00000000-0000-0000-0000-00000000005f"
  }
}
