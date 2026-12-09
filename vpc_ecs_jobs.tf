# =============================================================================
# In-VPC jobs for Airflow
#
# Astro's workers sit outside our VPC, so a DAG step that must reach a private
# resource (the election database) runs as a Fargate task inside the
# gp-master-api VPC instead, launched by gp-data-platform's VpcEcsTaskOperator.
# This file holds the AWS side Airflow needs. The cluster, the task security
# group and the database ingress are omni's (gp-api deploy,
# data-platform-jobs.ts); ARNs here are built from the shared names, so neither
# repository waits on the other's apply.
#
# The two secrets per environment hold Airflow connections as JSON and are
# filled by hand, so no credential passes through state.
# =============================================================================

locals {
  data_platform_jobs = "data-platform-jobs"

  data_platform_jobs_secrets = {
    for pair in setproduct(keys(local.astro_workload_identities), ["election-api-db", "databricks"]) :
    "${pair[0]}/${pair[1]}" => { env = pair[0], name = pair[1] }
  }

  # Injected as the env vars airflow.sdk reads, so the steps' existing
  # get_connection calls resolve with no Airflow server.
  data_platform_jobs_connection_env = {
    "election-api-db" = "AIRFLOW_CONN_ELECTION_API_DB"
    "databricks"      = "AIRFLOW_CONN_DATABRICKS"
  }

  data_platform_jobs_cluster_arn = {
    for env in keys(local.astro_workload_identities) :
    env => "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${local.data_platform_jobs}-${env}"
  }
}

resource "aws_ecr_repository" "data_platform_jobs" {
  name = local.data_platform_jobs
  # The DAG pins a commit sha; immutable tags keep that sha one image.
  image_tag_mutability = "IMMUTABLE"
  tags                 = { Project = local.data_platform_jobs }

  image_scanning_configuration {
    scan_on_push = true
  }
}

# By age, not count: dev and prod share the repository and each pins its own
# sha, so a count rule would expire prod's pin once enough dev builds pass it.
# A year outlasts any pin left in place; untagged layers go after a week.
resource "aws_ecr_lifecycle_policy" "data_platform_jobs" {
  repository = aws_ecr_repository.data_platform_jobs.name
  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expire untagged images after 7 days"
        selection    = { tagStatus = "untagged", countType = "sinceImagePushed", countUnit = "days", countNumber = 7 }
        action       = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Expire images pushed more than 365 days ago"
        selection    = { tagStatus = "any", countType = "sinceImagePushed", countUnit = "days", countNumber = 365 }
        action       = { type = "expire" }
      },
    ]
  })
}

resource "aws_cloudwatch_log_group" "data_platform_jobs" {
  for_each = local.astro_workload_identities

  name              = "/ecs/${local.data_platform_jobs}-${each.key}"
  retention_in_days = 90
  tags              = { Project = local.data_platform_jobs, Environment = each.key }
}

resource "aws_secretsmanager_secret" "data_platform_jobs" {
  for_each = local.data_platform_jobs_secrets

  name        = "${local.data_platform_jobs}/${each.key}"
  description = "Airflow connection JSON (${each.value.name}) for the ${each.value.env} in-VPC jobs. Value set by hand."
  tags        = { Project = local.data_platform_jobs, Environment = each.value.env }
}

# -----------------------------------------------------------------------------
# Execution role: what ECS uses to start the task. The container itself calls
# no AWS API, so there is no task role.
# -----------------------------------------------------------------------------

resource "aws_iam_role" "data_platform_jobs_execution" {
  for_each = local.astro_workload_identities

  name        = "${local.data_platform_jobs}-execution-${each.key}"
  description = "Starts the ${each.key} in-VPC Airflow job tasks: image pull, logs, and their two secrets."
  tags        = { Project = local.data_platform_jobs, Environment = each.key }

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "data_platform_jobs_execution" {
  for_each = local.astro_workload_identities

  name = "start-job-task"
  role = aws_iam_role.data_platform_jobs_execution[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Sid      = "PullJobImage"
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"]
        Resource = aws_ecr_repository.data_platform_jobs.arn
      },
      {
        Sid      = "WriteJobLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.data_platform_jobs[each.key].arn}:*"
      },
      {
        Sid    = "ReadJobConnections"
        Effect = "Allow"
        Action = "secretsmanager:GetSecretValue"
        Resource = [
          for k, s in local.data_platform_jobs_secrets :
          aws_secretsmanager_secret.data_platform_jobs[k].arn if s.env == each.key
        ]
      },
    ]
  })
}

# -----------------------------------------------------------------------------
# Task definition family. Airflow registers a revision per run with the pinned
# image (ECS cannot override an image at run time); everything else here is
# copied into that revision unchanged.
# -----------------------------------------------------------------------------

resource "aws_ecs_task_definition" "data_platform_jobs" {
  for_each = local.astro_workload_identities

  family                   = "${local.data_platform_jobs}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  # Starting size; resize from the first dev run's peak.
  cpu                = "1024"
  memory             = "4096"
  execution_role_arn = aws_iam_role.data_platform_jobs_execution[each.key].arn
  tags               = { Project = local.data_platform_jobs, Environment = each.key }

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([{
    name      = "job"
    image     = "${aws_ecr_repository.data_platform_jobs.repository_url}:bootstrap"
    essential = true
    secrets = [
      for k, s in local.data_platform_jobs_secrets : {
        name      = local.data_platform_jobs_connection_env[s.name]
        valueFrom = aws_secretsmanager_secret.data_platform_jobs[k].arn
      } if s.env == each.key
    ]
    environment = [
      { name = "AIRFLOW_VAR_DATABRICKS_CONN_ID", value = "databricks" },
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.data_platform_jobs[each.key].name
        awslogs-region        = var.aws_region
        awslogs-stream-prefix = "job"
      }
    }
  }])
}

# -----------------------------------------------------------------------------
# Launcher role: what the Astro deployment assumes to run and watch the tasks.
# -----------------------------------------------------------------------------

resource "aws_iam_role" "airflow_ecs_launcher" {
  for_each = local.astro_workload_identities

  name        = "airflow-ecs-launcher-${each.key}"
  description = "Assumed by the ${each.key} Astro deployment to run in-VPC job tasks on ${local.data_platform_jobs}-${each.key}."
  tags        = { Project = local.data_platform_jobs, Environment = each.key }

  assume_role_policy = local.astro_assume_role_policy[each.key]
}

resource "aws_iam_role_policy" "airflow_ecs_launcher" {
  for_each = local.astro_workload_identities

  name = "run-job-tasks"
  role = aws_iam_role.airflow_ecs_launcher[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "RunJobTasks"
        Effect   = "Allow"
        Action   = "ecs:RunTask"
        Resource = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:task-definition/${local.data_platform_jobs}-${each.key}:*"
        Condition = {
          ArnEquals = { "ecs:cluster" = local.data_platform_jobs_cluster_arn[each.key] }
        }
      },
      {
        Sid      = "WatchJobTasks"
        Effect   = "Allow"
        Action   = ["ecs:DescribeTasks", "ecs:StopTask"]
        Resource = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:task/${local.data_platform_jobs}-${each.key}/*"
      },
      {
        # reattach finds a retried step's still-running task by startedBy.
        Sid      = "FindJobTasks"
        Effect   = "Allow"
        Action   = "ecs:ListTasks"
        Resource = "*"
        Condition = {
          ArnEquals = { "ecs:cluster" = local.data_platform_jobs_cluster_arn[each.key] }
        }
      },
      {
        # Takes no resource ARN. Read-only, so it widens nothing.
        Sid      = "ReadJobTaskDefinition"
        Effect   = "Allow"
        Action   = "ecs:DescribeTaskDefinition"
        Resource = "*"
      },
      {
        # The DAG pins its image by registering a revision of its own family.
        # Scoped to that family, because the next run copies the newest
        # revision, so a launcher able to register into the other
        # environment's family could break or steer that environment's runs.
        Sid      = "PinJobImage"
        Effect   = "Allow"
        Action   = "ecs:RegisterTaskDefinition"
        Resource = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:task-definition/${local.data_platform_jobs}-${each.key}:*"
      },
      {
        Sid      = "PassExecutionRole"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = aws_iam_role.data_platform_jobs_execution[each.key].arn
        Condition = {
          StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" }
        }
      },
      {
        Sid      = "ReadJobLogs"
        Effect   = "Allow"
        Action   = ["logs:GetLogEvents", "logs:FilterLogEvents"]
        Resource = "${aws_cloudwatch_log_group.data_platform_jobs[each.key].arn}:*"
      },
    ]
  })
}
