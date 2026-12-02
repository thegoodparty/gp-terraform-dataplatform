# BallotReady drops weekly CSVs into s3://goodparty-ballotready. This is the read
# path a COPY INTO job needs. Same-account bucket, so an identity policy is enough:
# no bucket-policy edit and no KMS grant (SSE-S3).

locals {
  ballotready_bucket = "goodparty-ballotready"
  ballotready_role   = "ballotready-s3-reader"
  ballotready_tags   = { Project = "ballotready-s3" }
}

resource "databricks_storage_credential" "ballotready" {
  name      = local.ballotready_role
  read_only = true
  comment   = "Reads BallotReady's weekly CSV exports, for the COPY INTO job landing raw.ballotready."

  aws_iam_role {
    role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.ballotready_role}"
  }

  # Create validates the named role, which does not exist yet; the external
  # location validates the trust instead.
  skip_validation = true
}

data "databricks_aws_unity_catalog_assume_role_policy" "ballotready" {
  aws_account_id = data.aws_caller_identity.current.account_id
  role_name      = local.ballotready_role
  external_id    = databricks_storage_credential.ballotready.aws_iam_role[0].external_id
}

resource "aws_iam_role" "ballotready" {
  name        = local.ballotready_role
  description = "Assumed by Databricks (Unity Catalog) to read BallotReady's S3 deliveries."
  tags        = local.ballotready_tags

  assume_role_policy = data.databricks_aws_unity_catalog_assume_role_policy.ballotready.json
}

resource "aws_iam_role_policy" "ballotready" {
  name = "ballotready-s3-read"
  role = aws_iam_role.ballotready.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadDeliveredObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion"]
        Resource = "arn:aws:s3:::${local.ballotready_bucket}/*"
      },
      {
        Sid      = "ReadBucketLocation"
        Effect   = "Allow"
        Action   = "s3:GetBucketLocation"
        Resource = "arn:aws:s3:::${local.ballotready_bucket}"
      },
      {
        Sid      = "ListDeliveries"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = "arn:aws:s3:::${local.ballotready_bucket}"
      },
      {
        # The generated trust's self-assume names the account root, so without
        # this the self-assume is denied despite the trust.
        Sid      = "SelfAssumeForUnityCatalog"
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.ballotready_role}"
      },
    ]
  })
}

resource "time_sleep" "ballotready_iam_propagation" {
  depends_on      = [aws_iam_role_policy.ballotready]
  create_duration = "15s"
}

resource "databricks_external_location" "ballotready" {
  # Trailing slash: this is the bucket root, where COPY INTO requires it. The files
  # are both at the root and under city_county_handoff/.
  url             = "s3://${local.ballotready_bucket}/"
  name            = "ballotready_s3"
  credential_name = databricks_storage_credential.ballotready.name
  comment         = "BallotReady's weekly CSV deliveries, read-only. Written by BallotReady from its own account."
  read_only       = true
  # Holds no data of its own: removing this pointer deletes nothing in S3.
  force_destroy = true

  depends_on = [time_sleep.ballotready_iam_propagation]
}

resource "databricks_grants" "ballotready_external_location" {
  external_location = databricks_external_location.ballotready.id

  # To the loader SP, not ballotready_ingestor: the admin role is nested in every
  # source's group, so a group grant would let elevated admin sessions read these.
  grant {
    principal  = databricks_service_principal.raw_source_loader["ballotready"].application_id
    privileges = ["READ_FILES"]
  }

  # Referencing the SP only orders this after creation, not after the workspace
  # assignment. On a first apply both are new, so without this the grant can fail.
  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}
