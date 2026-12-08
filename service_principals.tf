# =============================================================================
# Terraform-Managed Service Principals
# =============================================================================
# Service principals created and fully managed by Terraform.
# Pre-existing SPs (looked up via data sources) remain in groups.tf.

locals {
  airflow_service_principals = {
    airflow     = "airflow"
    airflow_dev = "airflow_dev"
  }
}

resource "databricks_service_principal" "airflow" {
  for_each     = local.airflow_service_principals
  provider     = databricks.account
  display_name = each.value
  lifecycle { prevent_destroy = true }
}

# Assign to workspace so they can access workspace-level resources
resource "databricks_mws_permission_assignment" "airflow" {
  for_each     = local.airflow_service_principals
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.airflow[each.key].id
  permissions  = ["USER"]
}

# dbt Cloud staging service principal for the staging deployment environment
resource "databricks_service_principal" "dbt_cloud_staging" {
  provider     = databricks.account
  display_name = "dbt_cloud_staging"
  lifecycle { prevent_destroy = true }
}

resource "databricks_mws_permission_assignment" "dbt_cloud_staging" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.dbt_cloud_staging.id
  permissions  = ["USER"]
}

resource "databricks_service_principal" "segment_storage" {
  provider     = databricks.account
  display_name = "segment_storage"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "segment_storage" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.segment_storage.id
  permissions  = ["USER"]
}

# Sigma Computing service principal for the BI POV.
# Mart access via group membership in groups.tf;
# dedicated wh-sigma-pov warehouse grant in permissions.tf.
resource "databricks_service_principal" "sigma" {
  provider     = databricks.account
  display_name = "sigma"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "sigma" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.sigma.id
  permissions  = ["USER"]
}

resource "databricks_service_principal" "icp_finder" {
  provider     = databricks.account
  display_name = "icp-finder"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "icp_finder" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.icp_finder.id
  permissions  = ["USER"]
}

# Read-only SP for the analytics governance loop. Authenticates via GitHub OIDC
# federation (below), so there is no client secret to rotate.
resource "databricks_service_principal" "product_analytics" {
  provider     = databricks.account
  display_name = "product_analytics"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "product_analytics" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.product_analytics.id
  permissions  = ["USER"]
}

# Only runs on omni's main branch can authenticate; a job-level `environment:`
# would change the token subject and break this.
resource "databricks_service_principal_federation_policy" "product_analytics_github" {
  provider             = databricks.account
  service_principal_id = tonumber(databricks_service_principal.product_analytics.id)

  oidc_policy = {
    issuer    = "https://token.actions.githubusercontent.com"
    audiences = ["https://github.com/thegoodparty"]
    subject   = "repo:thegoodparty/omni:ref:refs/heads/main"
  }
}

# Win and Serve product agent service principals. OAuth M2M credentials generated manually.
resource "databricks_service_principal" "agent" {
  for_each     = local.agent_products
  provider     = databricks.account
  display_name = each.value.sp_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "agent" {
  for_each     = local.agent_products
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.agent[each.key].id
  permissions  = ["USER"]
}

# The gp-api application's read-only principal for direct SQL against its
# mart. OAuth M2M credentials generated manually; see README.
resource "databricks_service_principal" "gp_api" {
  provider     = databricks.account
  display_name = local.gp_api.sp_name

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "gp_api" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.gp_api.id
  permissions  = ["USER"]
}

# The delegate SP: one principal for both the Swarm agent and the PR reviewer.
# An account admin creates its OAuth M2M secret by hand after apply. Its only
# role is analyst (roles.tf): it reads prod masked and, like any analyst, can
# create its own schemas in dev. The secret is scoped `sql`, not the
# read-only scope, which also blocks governance.pseudonym(); Terraform does not
# record that scope, so regenerating the secret is a change to review.
resource "databricks_service_principal" "delegate" {
  provider     = databricks.account
  display_name = "sp_delegate"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "delegate" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.delegate.id
  permissions  = ["USER"]
}

# sheriff, the Slack /breakglass tool, grants and removes Assume on the
# pii_viewer, transformer and admin roles through this SP. Its only right is
# roles/group.manager on those three groups, which an account admin grants by
# hand: group rule sets stay out of Terraform so an apply never reverts a live
# Assume grant. The workspace assignment is for SCIM reads (who is asking, and
# their groups); it holds no data privileges.
resource "databricks_service_principal" "sheriff" {
  provider     = databricks.account
  display_name = "sheriff-databricks"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "sheriff" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.sheriff.id
  permissions  = ["USER"]
}

# GitHub OIDC federation for this repo's CI, which runs as the github-action SP
# (data source in groups.tf). One subject per caller: PR plans, Deploy's plan on
# main, and the apply job, which runs in the `production` environment.
locals {
  terraform_ci_oidc_subjects = {
    pull_request = "repo:thegoodparty/gp-terraform-dataplatform:pull_request"
    main         = "repo:thegoodparty/gp-terraform-dataplatform:ref:refs/heads/main"
    production   = "repo:thegoodparty/gp-terraform-dataplatform:environment:production"
  }
}

resource "databricks_service_principal_federation_policy" "github_action_ci" {
  for_each             = local.terraform_ci_oidc_subjects
  provider             = databricks.account
  service_principal_id = tonumber(data.databricks_service_principal.github_action.id)
  description          = "gp-terraform-dataplatform CI: ${each.key}"

  oidc_policy = {
    issuer    = "https://token.actions.githubusercontent.com"
    audiences = ["https://github.com/thegoodparty"]
    subject   = each.value
  }
}

# Entitlements are workspace-scoped and not covered by OAuth scopes: without
# databricks_sql_access the SQL warehouse refuses the session with a 403. These
# principals inherited it from a Databricks-created users-clone group until that
# group was removed, so the grant now lives on a group Terraform owns.
resource "databricks_group" "airflow_sql_access" {
  provider     = databricks.account
  display_name = "airflow_sql_access"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_group_member" "airflow_sql_access" {
  for_each  = local.airflow_service_principals
  provider  = databricks.account
  group_id  = databricks_group.airflow_sql_access.id
  member_id = databricks_service_principal.airflow[each.key].id
}

resource "databricks_mws_permission_assignment" "airflow_sql_access" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_group.airflow_sql_access.id
  permissions  = ["USER"]
}

# Entitlements of an account-level group can only be set once it is assigned to
# the workspace, and only through the workspace provider.
resource "databricks_entitlements" "airflow_sql_access" {
  group_id              = databricks_group.airflow_sql_access.id
  databricks_sql_access = true

  depends_on = [databricks_mws_permission_assignment.airflow_sql_access]
}
