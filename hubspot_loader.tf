# =============================================================================
# HubSpot companion loader
# =============================================================================
# A dedicated identity for the Airflow DAGs that land HubSpot office holders and
# activity-to-contact associations into raw.hubspot. Deliberately not a member of
# ingestor: that role writes every raw schema, and the point of a per-source
# principal is that this one reads and writes raw.hubspot alone.
#
# A group is the principal the grants name, so splitting HubSpot out of ingestor
# later, or adding a second loader identity, is a membership change rather than a
# grant rewrite. A masking policy on raw would name the group directly too.
#
# The read is deliberately table-level. A schema grant of SELECT or MODIFY would
# inherit to every table in raw.hubspot, contacts, companies, owners and emails
# included, and the table grants below would then add nothing.
resource "databricks_group" "hubspot_ingestor" {
  provider     = databricks.account
  display_name = "hubspot_ingestor"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "hubspot_ingestor" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_group.hubspot_ingestor.id
  permissions  = ["USER"]
}

# An account admin mints this SP's OAuth secret by hand after apply. Terraform
# never holds it: databricks_service_principal_secret records the value in state,
# so the secret is made in the account console and put straight into the Astro
# connection.
resource "databricks_service_principal" "hubspot_loader" {
  provider     = databricks.account
  display_name = "sp_hubspot_loader"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "hubspot_loader" {
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.hubspot_loader.id
  permissions  = ["USER"]
}

resource "databricks_group_member" "hubspot_loader" {
  provider  = databricks.account
  group_id  = databricks_group.hubspot_ingestor.id
  member_id = databricks_service_principal.hubspot_loader.id
}

# USE_SCHEMA reaches this schema and no other raw one. CREATE_TABLE is what makes
# the loader the owner of the tables it creates, which is why it needs no MODIFY
# or SELECT grant on its own landing tables.
resource "databricks_grant" "raw_hubspot_hubspot_ingestor" {
  schema     = databricks_schema.raw_hubspot.id
  principal  = databricks_group.hubspot_ingestor.display_name
  privileges = ["USE_SCHEMA", "CREATE_TABLE"]

  depends_on = [databricks_group_member.hubspot_loader]
}

# The worklist query's reads, and nothing else: contacts, companies, owners and
# emails stay out of reach.
resource "databricks_grant" "raw_hubspot_activity_select" {
  for_each   = toset(["calls", "meetings", "notes", "tasks"])
  table      = "${databricks_catalog.raw.name}.hubspot.${each.value}"
  principal  = databricks_group.hubspot_ingestor.display_name
  privileges = ["SELECT"]

  depends_on = [databricks_group_member.hubspot_loader]
}
