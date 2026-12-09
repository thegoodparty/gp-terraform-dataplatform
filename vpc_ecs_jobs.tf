# =============================================================================
# In-VPC jobs for Airflow
#
# Astro's workers sit outside our VPC, so a DAG step that must reach a private
# resource (the election database) runs as a Fargate task inside the
# gp-master-api VPC instead, launched by gp-data-platform's VpcEcsTaskOperator.
# This file holds the AWS side Airflow needs. The cluster, the task security
# group and the database ingress are omni's (gp-api deploy,
# data-platform-jobs.ts). The cluster ARN is built from the shared name, but
# the security group is looked up, so omni must apply first or plan fails here.
#
# Astro never calls ecs:RunTask. IAM has no condition key for a task's subnets
# or security groups, so an identity that can run tasks can attach any
# environment's security group and reach that environment's database. Each
# environment instead gets a launcher function that holds its own cluster,
# network placement and base revision, and Astro may invoke only its own.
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

  # gp-master-api VPC and its private subnets (omni, gp-api deploy vpc.ts).
  data_platform_jobs_vpc_id  = "vpc-0763fa52c32ebcf6a"
  data_platform_jobs_subnets = ["subnet-053357b931f0524d4", "subnet-0bb591861f72dcb7f"]

  data_platform_jobs_cluster_arn = {
    for env in keys(local.astro_workload_identities) :
    env => "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/${local.data_platform_jobs}-${env}"
  }
}

# omni's (data-platform-jobs.ts, gp-api deploy), looked up so the launcher's
# placement is pinned here rather than passed in by Airflow.
data "aws_security_group" "data_platform_jobs" {
  for_each = local.astro_workload_identities
  name     = "${local.data_platform_jobs}-${each.key}"
  vpc_id   = local.data_platform_jobs_vpc_id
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

# Only untagged layers expire. Every tagged image is a commit sha some
# environment may still pin, and a stable job can keep one pin for years; a
# count or age rule on tagged images would eventually delete a live pin. The
# repository is small, so keeping them costs little.
resource "aws_ecr_lifecycle_policy" "data_platform_jobs" {
  repository = aws_ecr_repository.data_platform_jobs.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire untagged images after 7 days"
      selection    = { tagStatus = "untagged", countType = "sinceImagePushed", countUnit = "days", countNumber = 7 }
      action       = { type = "expire" }
    }]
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
# Task definition family. Terraform's revision is the launcher's base: it
# registers a copy with only the pinned image changed (ECS cannot override an
# image at run time), and always copies this revision, never the newest, so a
# Terraform apply is always the recovery from a bad one.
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

# -----------------------------------------------------------------------------
# Launcher function: the only thing that starts job tasks. Its settings come
# from Terraform, not from the caller.
# -----------------------------------------------------------------------------

# Written at plan time and read at apply time, on a different runner: the plan
# artifact (tf-plan.yaml) carries it and tf-apply.yaml restores it here. Not
# under a dot directory, which upload-artifact skips.
data "archive_file" "vpc_ecs_launcher" {
  type        = "zip"
  source_file = "${path.module}/lambdas/vpc_ecs_launcher/handler.py"
  output_path = "${path.module}/build/vpc_ecs_launcher.zip"
}

resource "aws_iam_role" "vpc_ecs_launcher_function" {
  for_each = local.astro_workload_identities

  name        = "${local.data_platform_jobs}-launcher-${each.key}"
  description = "Runs the ${each.key} launcher function: starts job tasks with the ${each.key} network placement."
  tags        = { Project = local.data_platform_jobs, Environment = each.key }

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "vpc_ecs_launcher_function" {
  for_each = local.astro_workload_identities

  name = "start-job-tasks"
  role = aws_iam_role.vpc_ecs_launcher_function[each.key].id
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
        # Neither action is reliably scopable by family. Only this function
        # holds them, and it copies only Terraform's own revision.
        Sid      = "PinJobImage"
        Effect   = "Allow"
        Action   = ["ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition", "ecs:ListTaskDefinitions"]
        Resource = "*"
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
        Sid      = "WriteFunctionLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.vpc_ecs_launcher[each.key].arn}:*"
      },
    ]
  })
}

resource "aws_cloudwatch_log_group" "vpc_ecs_launcher" {
  for_each = local.astro_workload_identities

  name              = "/aws/lambda/${local.data_platform_jobs}-launcher-${each.key}"
  retention_in_days = 90
  tags              = { Project = local.data_platform_jobs, Environment = each.key }
}

resource "aws_lambda_function" "vpc_ecs_launcher" {
  for_each = local.astro_workload_identities

  function_name    = "${local.data_platform_jobs}-launcher-${each.key}"
  description      = "Starts ${each.key} in-VPC Airflow job tasks with fixed ${each.key} network placement."
  role             = aws_iam_role.vpc_ecs_launcher_function[each.key].arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  filename         = data.archive_file.vpc_ecs_launcher.output_path
  source_code_hash = data.archive_file.vpc_ecs_launcher.output_base64sha256
  timeout          = 60
  tags             = { Project = local.data_platform_jobs, Environment = each.key }

  environment {
    variables = {
      CLUSTER              = "${local.data_platform_jobs}-${each.key}"
      SUBNETS              = join(",", local.data_platform_jobs_subnets)
      SECURITY_GROUP       = data.aws_security_group.data_platform_jobs[each.key].id
      BASE_TASK_DEFINITION = aws_ecs_task_definition.data_platform_jobs[each.key].arn
      IMAGE_REPOSITORY     = aws_ecr_repository.data_platform_jobs.repository_url
    }
  }

  depends_on = [aws_cloudwatch_log_group.vpc_ecs_launcher]
}

# -----------------------------------------------------------------------------
# Astro's role: invoke its own launcher, then watch, stop and read its tasks.
# No RunTask, RegisterTaskDefinition or PassRole.
# -----------------------------------------------------------------------------

resource "aws_iam_role" "airflow_ecs_launcher" {
  for_each = local.astro_workload_identities

  name        = "airflow-ecs-launcher-${each.key}"
  description = "Assumed by the ${each.key} Astro deployment to start in-VPC job tasks through its own launcher function and watch them."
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
        Sid      = "InvokeOwnLauncher"
        Effect   = "Allow"
        Action   = "lambda:InvokeFunction"
        Resource = aws_lambda_function.vpc_ecs_launcher[each.key].arn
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
        Sid      = "ReadJobLogs"
        Effect   = "Allow"
        Action   = ["logs:GetLogEvents", "logs:FilterLogEvents"]
        Resource = "${aws_cloudwatch_log_group.data_platform_jobs[each.key].arn}:*"
      },
    ]
  })
}
