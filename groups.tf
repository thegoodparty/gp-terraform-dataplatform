# Account-level groups for Unity Catalog
# These groups must be created at the account level to grant Unity Catalog permissions

# Data sources for service principals (managed outside Terraform)
data "databricks_service_principal" "dbt_cloud" {
  provider     = databricks.account
  display_name = "dbt_cloud"
}

data "databricks_service_principal" "airbyte" {
  provider     = databricks.account
  display_name = "airbyte"
}

data "databricks_service_principal" "ai_infra" {
  provider     = databricks.account
  display_name = "ai-infra"
}

data "databricks_service_principal" "github_action" {
  provider     = databricks.account
  display_name = "github-action"
}

# Data sources for existing groups (managed outside Terraform)
data "databricks_group" "account_users" {
  provider     = databricks.account
  display_name = "account users"
}

data "databricks_group" "admin_group" {
  provider     = databricks.account
  display_name = "admin group"
}

data "databricks_group" "data_engineers" {
  provider     = databricks.account
  display_name = "data-engineers"
}

data "databricks_group" "dbt_users" {
  provider     = databricks.account
  display_name = "dbt-users"
}

data "databricks_group" "token_users" {
  provider     = databricks.account
  display_name = "token-users"
}

# Add Airflow service principals to token-users group
resource "databricks_group_member" "airflow_token_users" {
  for_each  = local.airflow_service_principals
  provider  = databricks.account
  group_id  = data.databricks_group.token_users.id
  member_id = databricks_service_principal.airflow[each.key].id
}

# Dynamic mart reader groups from YAML configuration
resource "databricks_group" "mart_readers_account" {
  for_each = local.marts_map
  provider = databricks.account

  display_name = "mart_${each.key}_readers"

  lifecycle {
    prevent_destroy = true
  }
}

# The single Sigma connection runs as the sigma SP, so every mart Sigma serves is
# a membership here. Which Sigma users see which schema is decided in Sigma's own
# grants (Sigma is PAT-only on our plan, so Databricks never sees the person).
# Inherits: USE_CATALOG (via catalog_main),
#           USE_SCHEMA + SELECT (via mart_schemas)
# SQL warehouse CAN_USE on wh-sigma-pov is granted in permissions.tf.
resource "databricks_group_member" "sigma_in_mart_civics_readers" {
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account["civics"].id
  member_id = databricks_service_principal.sigma.id
}

resource "databricks_group_member" "sigma_in_mart_analytics_readers" {
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account["analytics"].id
  member_id = databricks_service_principal.sigma.id
}

# Finance is restricted: in Sigma, only the finance team holds a grant on this
# schema, and non-admin seats cannot write custom SQL against the connection.
resource "databricks_group_member" "sigma_in_mart_finance_readers" {
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account[local.finance_mart].id
  member_id = databricks_service_principal.sigma.id
}

resource "databricks_group_member" "product_analytics_in_mart_analytics_readers" {
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account["analytics"].id
  member_id = databricks_service_principal.product_analytics.id
}

resource "databricks_group_member" "icp_finder_in_mart_civics_readers" {
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account["civics"].id
  member_id = databricks_service_principal.icp_finder.id
}

# Each product agent SP reads only its own mart, via that mart's reader group.
resource "databricks_group_member" "agent_in_mart_readers" {
  for_each  = local.agent_products
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account[each.value.mart].id
  member_id = databricks_service_principal.agent[each.key].id
}

# Membership in each mart_<name>_readers group is managed in the Databricks
# console, one mart at a time: Sigma, the product agents and the agentic
# principals read a mart through its group, while people read every mart as
# analyst. The reverse-ETL job reads mart_sales_reverse_etl as the airflow
# service principal (catalog-level SELECT), so the SP is not a member.

# Assign account groups to workspace
# This makes the account-level groups visible and usable within the workspace

# Assign mart reader groups to workspace
resource "databricks_mws_permission_assignment" "mart_readers" {
  for_each     = local.marts_map
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_group.mart_readers_account[each.key].id
  permissions  = ["USER"]
}

# The gp-api reader SP reads only the gp_api mart, via that mart's reader group.
# Inherits: USE_CATALOG (via catalog_main),
#           USE_SCHEMA + SELECT (via mart_schemas)
# SQL warehouse CAN_USE on wh-gp-api is granted in permissions.tf.
resource "databricks_group_member" "gp_api_in_mart_readers" {
  provider  = databricks.account
  group_id  = databricks_group.mart_readers_account[local.gp_api.mart].id
  member_id = databricks_service_principal.gp_api.id
}
