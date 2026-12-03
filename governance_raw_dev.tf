# A governance schema in raw and in dev, for the masking functions their
# policies will name. A policy can only name a function in its own catalog, so
# each catalog needs its own copy; dbt's prod run builds them here. The
# functions read the one salt in the prod governance schema, so a value hashes
# alike in all three catalogs. Nothing here masks anything on its own.
locals {
  enforced_catalogs = {
    raw = databricks_catalog.raw.name
    dev = databricks_catalog.dev.name
  }
}

resource "databricks_schema" "enforced_governance" {
  for_each = local.enforced_catalogs

  catalog_name = each.value
  name         = "governance"
  comment      = "Masking and row-filter functions for this catalog's policies. Built by dbt's prod run."

  properties = {
    managed_by = "terraform"
    purpose    = "governance"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_raw,
    databricks_grants.catalog_dev,
  ]
}

# Mirrors the prod governance grants. EXECUTE goes to account users, not just
# analyst, because the policies on these catalogs apply to account users and a
# masked reader outside analyst still has to run the mask. The body is no secret.
resource "databricks_grants" "enforced_governance" {
  for_each = local.enforced_catalogs

  schema = databricks_schema.enforced_governance[each.key].id

  grant {
    principal  = data.databricks_service_principal.dbt_cloud.application_id
    privileges = ["USE_SCHEMA", "CREATE_FUNCTION"]
  }

  grant {
    principal  = data.databricks_group.account_users.display_name
    privileges = ["USE_SCHEMA", "EXECUTE"]
  }

  # Creating a policy needs EXECUTE on the function it names.
  grant {
    principal  = data.databricks_service_principal.github_action.application_id
    privileges = ["EXECUTE"]
  }
}
