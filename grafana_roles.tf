# =============================================================================
# Roles Grafana assumes
# =============================================================================
# sp_grafana (service_principals.tf) is the only Grafana identity. It is not a
# member of any role, so a token requested without assume_group carries no
# grant. Each role here is an account group with the narrow rights one kind of
# Grafana alert needs, and sp_grafana holds Assume on it directly.
#
# Unlike the people roles in roles.tf, Assume on these groups is managed here:
# no person requests them through sheriff, so no live grant can be overwritten.

# Reads the state of the gp-api CDC pipelines and their event logs, and no
# data table. Grants are in gp_api_cdc.tf and permissions.tf.
resource "databricks_group" "role_cdc_observer" {
  provider     = databricks.account
  display_name = "cdc_observer"

  lifecycle {
    prevent_destroy = true
  }
}

# A role must be assigned to the workspace it is used in.
resource "databricks_mws_permission_assignment" "role_cdc_observer" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_group.role_cdc_observer.id
  permissions  = ["USER"]
}

# Authoritative for the group's rule set: github-action manages the group, and
# sp_grafana may assume it. Nobody else can assume it.
resource "databricks_access_control_rule_set" "role_cdc_observer" {
  provider = databricks.account
  name     = "accounts/${var.databricks_account_id}/groups/${databricks_group.role_cdc_observer.id}/ruleSets/default"

  grant_rules {
    principals = [data.databricks_service_principal.github_action.acl_principal_id]
    role       = "roles/group.manager"
  }

  grant_rules {
    principals = [databricks_service_principal.grafana.acl_principal_id]
    role       = "roles/group.assumer"
  }
}
