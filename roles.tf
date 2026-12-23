# Governance roles (Unity Catalog RBAC). A role is an account-level group that a
# person or job assumes for a session. A higher role joins a lower one and
# inherits its privileges:
#
#   admin -> transformer -> pii_viewer -> analyst
#         -> ingestor    -> analyst
#
#   analyst      reads prod with sensitive columns masked
#   pii_viewer   analyst, without the masks; reads raw
#   transformer  pii_viewer, plus writing prod and dev
#   ingestor     analyst, plus owning and writing raw; masked on prod
#   admin        transformer and ingestor: reads everything in the clear and
#                writes everywhere
#
# Assume on pii_viewer and transformer is granted outside Terraform (account
# rule sets that sheriff writes), so that nothing here overwrites a live grant.
# admin's and ingest_observer's rule sets are here, because they name only
# groups and machines. People are not added here either.

resource "databricks_group" "role_analyst" {
  provider     = databricks.account
  display_name = "analyst"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_group" "role_pii_viewer" {
  provider     = databricks.account
  display_name = "pii_viewer"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_group" "role_transformer" {
  provider     = databricks.account
  display_name = "transformer"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_group" "role_ingestor" {
  provider     = databricks.account
  display_name = "ingestor"

  lifecycle {
    prevent_destroy = true
  }
}

# Reads the health of ingestion: the state of ingest pipelines and their event
# logs, and no data table. Who assumes it is decided by the actor
# (service_principals.tf), not here. Grants are next to what they cover
# (gp_api_cdc.tf, permissions.tf).
resource "databricks_group" "role_ingest_observer" {
  provider     = databricks.account
  display_name = "ingest_observer"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_group" "role_admin" {
  provider     = databricks.account
  display_name = "admin"

  lifecycle {
    prevent_destroy = true
  }
}

# The people group. Members are added in the console, because this repository is
# public. It holds no grants, so nested in analyst it gives members analyst only.
resource "databricks_group" "staff" {
  provider     = databricks.account
  display_name = "staff"

  lifecycle {
    prevent_destroy = true
  }
}

# A member inherits the group's privileges, so the higher role is the member.
resource "databricks_group_member" "pii_viewer_in_analyst" {
  provider  = databricks.account
  group_id  = databricks_group.role_analyst.id
  member_id = databricks_group.role_pii_viewer.id
}

resource "databricks_group_member" "staff_in_analyst" {
  provider  = databricks.account
  group_id  = databricks_group.role_analyst.id
  member_id = databricks_group.staff.id
}

resource "databricks_group_member" "transformer_in_pii_viewer" {
  provider  = databricks.account
  group_id  = databricks_group.role_pii_viewer.id
  member_id = databricks_group.role_transformer.id
}

# dbt Cloud's prod builds run as dbt_cloud, so it holds transformer's rights.
resource "databricks_group_member" "dbt_cloud_in_transformer" {
  provider  = databricks.account
  group_id  = databricks_group.role_transformer.id
  member_id = data.databricks_service_principal.dbt_cloud.id
}

# The airflow principals run matcha, reverse-ETL and the election-api sync,
# which compare or ship real names, emails and phones, so they read in the
# clear. One principal per environment with the role it needs, rather than a
# split per job: each machine user stays a single service principal.
resource "databricks_group_member" "airflow_in_pii_viewer" {
  for_each  = local.airflow_service_principals
  provider  = databricks.account
  group_id  = databricks_group.role_pii_viewer.id
  member_id = databricks_service_principal.airflow[each.key].id
}

# icp-finder matches people to HubSpot contacts by email, so it reads in the
# clear. A direct member, like the airflow principals, because it cannot assume
# a role yet.
resource "databricks_group_member" "icp_finder_in_pii_viewer" {
  provider  = databricks.account
  group_id  = databricks_group.role_pii_viewer.id
  member_id = databricks_service_principal.icp_finder.id
}

# delegate (Swarm and the PR reviewer) reads prod masked, as analyst.
resource "databricks_group_member" "delegate_in_analyst" {
  provider  = databricks.account
  group_id  = databricks_group.role_analyst.id
  member_id = databricks_service_principal.delegate.id
}

resource "databricks_group_member" "ingestor_in_analyst" {
  provider  = databricks.account
  group_id  = databricks_group.role_analyst.id
  member_id = databricks_group.role_ingestor.id
}

# admin reaches analyst through both chains, so it needs no direct membership.
resource "databricks_group_member" "admin_in_transformer" {
  provider  = databricks.account
  group_id  = databricks_group.role_transformer.id
  member_id = databricks_group.role_admin.id
}

resource "databricks_group_member" "admin_in_ingestor" {
  provider  = databricks.account
  group_id  = databricks_group.role_ingestor.id
  member_id = databricks_group.role_admin.id
}

# The platform admins set up Databricks ingestion pipelines, which write raw as
# the person running them, so they take ingestor's write rights on raw. Already
# added in the console; creating a membership that exists is a no-op SCIM add.
# ingestor also writes prod, but the admin group owns the metastore, so it
# already holds every right on prod; this adds nothing there.
resource "databricks_group_member" "admin_group_in_ingestor" {
  provider  = databricks.account
  group_id  = databricks_group.role_ingestor.id
  member_id = data.databricks_group.admin_group.id
}

# Assigns the roles to the workspace (visibility only). Assume is granted separately.
resource "databricks_mws_permission_assignment" "role_groups" {
  for_each = {
    analyst     = databricks_group.role_analyst.id
    pii_viewer  = databricks_group.role_pii_viewer.id
    transformer = databricks_group.role_transformer.id
    ingestor    = databricks_group.role_ingestor.id
    admin       = databricks_group.role_admin.id

    ingest_observer = databricks_group.role_ingest_observer.id
  }
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = each.value
  permissions  = ["USER"]
}

# The people group gets the same workspace visibility as the role groups.
resource "databricks_mws_permission_assignment" "staff" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_group.staff.id
  permissions  = ["USER"]
}

# data-engineers can always assume admin, with no approval: the rule names the
# group, and who is in it stays in the console, since this repository is public.
# Everyone else reaches pii_viewer through sheriff's /breakglass, and cannot get
# transformer or admin.
#
# Authoritative: an apply replaces the rule set whole. sheriff keeps its
# manager rule, because data engineers are eventually meant to elevate to admin
# through /breakglass too. Until then sheriff does not offer admin, since every
# person eligible for it already has it, and a per-person grant it wrote here
# would be removed by the next apply. When that changes, the data-engineers
# rule goes and this rule set leaves Terraform, like pii_viewer's and
# transformer's, whose per-person grants an apply would otherwise revert.
# github-action keeps its manager rule, so Terraform can still manage the group
# once it no longer holds standing account admin.
resource "databricks_access_control_rule_set" "role_admin" {
  provider = databricks.account
  name     = "accounts/${var.databricks_account_id}/groups/${databricks_group.role_admin.id}/ruleSets/default"

  grant_rules {
    principals = [
      data.databricks_service_principal.github_action.acl_principal_id,
      databricks_service_principal.sheriff.acl_principal_id,
    ]
    role = "roles/group.manager"
  }

  grant_rules {
    principals = [data.databricks_group.data_engineers.acl_principal_id]
    role       = "roles/group.assumer"
  }
}

# Unlike the roles above, Assume on ingest_observer is managed here, because only
# machine actors assume it and none requests it through sheriff, so no live grant
# can be overwritten. Authoritative: github-action manages the group, and only
# the actors in local.ingest_observer_assumers may assume it. An assumer is never
# a member, because membership would give a token without a role the group's
# rights.
resource "databricks_access_control_rule_set" "role_ingest_observer" {
  provider = databricks.account
  name     = "accounts/${var.databricks_account_id}/groups/${databricks_group.role_ingest_observer.id}/ruleSets/default"

  grant_rules {
    principals = [data.databricks_service_principal.github_action.acl_principal_id]
    role       = "roles/group.manager"
  }

  grant_rules {
    principals = local.ingest_observer_assumers
    role       = "roles/group.assumer"
  }
}
