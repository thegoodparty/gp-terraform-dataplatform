# =============================================================================
# Raw sources: one role, one service principal and one schema per source
# =============================================================================
# Each source in raw has one writer. <source>_ingestor owns raw.<source>, and
# sp_<source>_loader is its only direct member and the identity the loading job
# runs as. The role holds USE_CATALOG on raw and nothing more at catalog level,
# so a source cannot reach another source's schema. Adding a source is an entry
# here.
#
# Neither role is in ingestor, which writes every raw schema; the sources still
# on ingestor move here one at a time.
#
# OAuth secrets are minted by hand in the account console and go straight into
# the loader's connection: databricks_service_principal_secret records the value
# in state.
locals {
  raw_sources = {
    amplitude = {
      comment = "Amplitude events and reference tables"
    }
    hubspot = {
      comment = "HubSpot CRM tables and the companion loader's landing tables"
    }
    ballotready = {
      comment = "BallotReady's weekly S3 CSV exports, landed append-only by COPY INTO"
    }
    # One source per gp-api environment, so a leaked dev credential cannot
    # write prod. gp_api_cdc.tf loads both.
    gp_api_dev = {
      comment = "gp-api Postgres (dev), schema public, by Lakeflow Connect CDC. Users' personal data. Timestamps without time zone and enums are strings."
    }
    gp_api = {
      comment = "gp-api Postgres (prod), schema public, by Lakeflow Connect CDC. Users' personal data. Timestamps without time zone and enums are strings."
    }
    ddhq = {
      comment = "DDHQ election results CSVs from the shared Google Drive folder"
    }
    techspeed = {
      comment = "TechSpeed candidate exports as native Google Sheets from the shared Google Drive folder"
    }
    # Loaded by hand, as admin, from the analyst tooling that gathers and
    # glosses the quotes; the loader has no job yet.
    resident_quotes = {
      comment = "Resident quotes for the Serve welcome map: real comments, their glosses and districts, and synthetic fallbacks. Verbatim comments can name a speaker or their address."
    }
    anthropic = {
      comment = "Claude Enterprise Analytics feeds landed by the Astro loader"
    }
  }
}

resource "databricks_group" "raw_source_ingestor" {
  for_each     = local.raw_sources
  provider     = databricks.account
  display_name = "${each.key}_ingestor"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "raw_source_ingestor" {
  for_each     = local.raw_sources
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_group.raw_source_ingestor[each.key].id
  permissions  = ["USER"]
}

resource "databricks_service_principal" "raw_source_loader" {
  for_each     = local.raw_sources
  provider     = databricks.account
  display_name = "sp_${each.key}_loader"

  lifecycle {
    prevent_destroy = true
  }
}

resource "databricks_mws_permission_assignment" "raw_source_loader" {
  for_each     = local.raw_sources
  provider     = databricks.account
  workspace_id = var.workspace_id
  principal_id = databricks_service_principal.raw_source_loader[each.key].id
  permissions  = ["USER"]
}

resource "databricks_group_member" "raw_source_loader" {
  for_each  = local.raw_sources
  provider  = databricks.account
  group_id  = databricks_group.raw_source_ingestor[each.key].id
  member_id = databricks_service_principal.raw_source_loader[each.key].id
}

# The admin role, not the admin group: fixing or reloading a source's data takes
# elevation, so no platform admin holds standing write on a source schema.
resource "databricks_group_member" "admin_in_raw_source_ingestor" {
  for_each  = local.raw_sources
  provider  = databricks.account
  group_id  = databricks_group.raw_source_ingestor[each.key].id
  member_id = databricks_group.role_admin.id
}

# Owning the schema lets the role create tables in it and manage grants on every
# table, but reading or writing a table takes ownership or a grant. A pipeline's
# tables belong to its run-as identity, which here is the source's loader.
resource "databricks_schema" "raw_source" {
  for_each     = local.raw_sources
  catalog_name = databricks_catalog.raw.name
  name         = each.key
  owner        = databricks_group.raw_source_ingestor[each.key].display_name
  comment      = each.value.comment

  properties = {
    managed_by = "terraform"
    purpose    = "raw_source"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_raw,
    databricks_mws_permission_assignment.raw_source_ingestor,
  ]
}

# Both schemas were imported under their own resources before this file.
moved {
  from = databricks_schema.raw_amplitude
  to   = databricks_schema.raw_source["amplitude"]
}

moved {
  from = databricks_schema.raw_hubspot
  to   = databricks_schema.raw_source["hubspot"]
}

moved {
  from = databricks_group.hubspot_ingestor
  to   = databricks_group.raw_source_ingestor["hubspot"]
}

moved {
  from = databricks_mws_permission_assignment.hubspot_ingestor
  to   = databricks_mws_permission_assignment.raw_source_ingestor["hubspot"]
}

moved {
  from = databricks_service_principal.hubspot_loader
  to   = databricks_service_principal.raw_source_loader["hubspot"]
}

moved {
  from = databricks_mws_permission_assignment.hubspot_loader
  to   = databricks_mws_permission_assignment.raw_source_loader["hubspot"]
}

moved {
  from = databricks_group_member.hubspot_loader
  to   = databricks_group_member.raw_source_loader["hubspot"]
}

# CI sets a pipeline's run_as to a loader, which needs the User role on it. The
# rule set is authoritative, so it keeps the creator's Manager role too.
resource "databricks_access_control_rule_set" "raw_source_loader" {
  for_each = local.raw_sources
  provider = databricks.account
  name     = "accounts/${var.databricks_account_id}/servicePrincipals/${databricks_service_principal.raw_source_loader[each.key].application_id}/ruleSets/default"

  grant_rules {
    principals = [data.databricks_service_principal.github_action.acl_principal_id]
    role       = "roles/servicePrincipal.manager"
  }

  grant_rules {
    principals = [data.databricks_service_principal.github_action.acl_principal_id]
    role       = "roles/servicePrincipal.user"
  }
}
