# =============================================================================
# BallotReady S3 read path
# =============================================================================
# BallotReady drops three full CSV exports into s3://goodparty-ballotready every
# Monday, plus two static reference files that have not changed since 2025-03-13.
# A COPY INTO job reads them through Unity Catalog and lands them in
# raw.ballotready, which raw_sources.tf gives to sp_ballotready_loader.
#
# Unlike bifrost_usage_storage.tf this bucket is in this account, so the role
# needs an identity policy and nothing else: no bucket-policy edit, and no KMS
# grant because the bucket is SSE-S3. The files sit at the bucket root as well as
# under city_county_handoff/, so the location is the root and the two helper
# prefixes a COPY INTO needs come from PATTERN rather than from the location.
#
# Order is credential -> assume-role-policy -> role, because the trust needs the
# credential's computed external_id. skip_validation on the credential is
# therefore required: its create validates a role that does not exist yet. The
# external location keeps validation on, so a successful apply proves the read.

locals {
  ballotready_bucket = "goodparty-ballotready"
  ballotready_role   = "ballotready-s3-reader"
  ballotready_tags   = { Project = "ballotready-s3" }

  # Hoisted out of the resource so the mocked-provider test can assert it: the
  # resource's own `policy` is unknown until apply, because it names the role.
  # Read only. BallotReady writes this bucket from its own account, and nothing
  # in this account ever puts an object in it.
  ballotready_role_policy = {
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadDeliveredObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:GetObjectVersion"]
        Resource = "arn:aws:s3:::${local.ballotready_bucket}/*"
      },
      {
        # Databricks resolves the bucket's region with this during apply-time
        # validation; without it the check can fail on a readable bucket.
        Sid      = "ReadBucketLocation"
        Effect   = "Allow"
        Action   = "s3:GetBucketLocation"
        Resource = "arn:aws:s3:::${local.ballotready_bucket}"
      },
      {
        # Unconditional on purpose. The location is the bucket root, so a prefix
        # condition would have to name every prefix, and a wrong one fails the
        # listing that COPY INTO's file bookkeeping depends on.
        Sid      = "ListDeliveries"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = "arn:aws:s3:::${local.ballotready_bucket}"
      },
      {
        # The generated trust's self-assume names the account root, which
        # delegates the decision to the identity policies. Without this the
        # self-assume is denied regardless of the trust.
        Sid      = "SelfAssumeForUnityCatalog"
        Effect   = "Allow"
        Action   = "sts:AssumeRole"
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.ballotready_role}"
      },
    ]
  }
}

# Constructed rather than read from a data source, so this resource depends on
# nothing and can run first.
resource "databricks_storage_credential" "ballotready" {
  name      = local.ballotready_role
  read_only = true
  comment   = "Reads BallotReady's weekly CSV exports, for the COPY INTO job landing raw.ballotready."

  aws_iam_role {
    role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.ballotready_role}"
  }

  # Required: create validates the named role, which does not exist yet. The
  # external location validates the trust instead.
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
  name   = "ballotready-s3-read"
  role   = aws_iam_role.ballotready.id
  policy = jsonencode(local.ballotready_role_policy)
}

# IAM propagation, before anything exercises the role. A policy written in this
# same apply is not always enforceable on the next call.
resource "time_sleep" "ballotready_iam_propagation" {
  depends_on      = [aws_iam_role_policy.ballotready]
  create_duration = "15s"
}

resource "databricks_external_location" "ballotready" {
  name = "ballotready_s3"
  # Trailing slash because this is the bucket root: COPY INTO requires it there,
  # and the files are both at the root and under city_county_handoff/.
  url             = "s3://${local.ballotready_bucket}/"
  credential_name = databricks_storage_credential.ballotready.name
  comment         = "BallotReady's weekly CSV deliveries, read-only. Written by BallotReady from its own account."
  # Set on both credential and location because a location defaults to read-write.
  read_only = true
  # Holds no data of its own: removing this pointer deletes nothing in S3.
  force_destroy = true

  depends_on = [time_sleep.ballotready_iam_propagation]
}

# READ FILES is what COPY INTO needs, and the job runs as the loader, so the SP
# holds it. Not the ballotready_ingestor group: the admin role is nested in every
# source's group, and a group grant would let elevated admin sessions read the
# files. Same shape as the HubSpot connection grant, which names the SP's
# application_id.
#
# The depends_on is the HubSpot grant's pattern and is not redundant: referencing
# the SP only orders this after the SP is created, not after it is assigned to the
# workspace. On the first apply both are new, so without this the grant can reach a
# principal that is not in the workspace yet and fail.
resource "databricks_grants" "ballotready_external_location" {
  external_location = databricks_external_location.ballotready.id

  grant {
    principal  = databricks_service_principal.raw_source_loader["ballotready"].application_id
    privileges = ["READ_FILES"]
  }

  depends_on = [databricks_mws_permission_assignment.raw_source_loader]
}
