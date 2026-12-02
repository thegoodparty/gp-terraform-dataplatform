# The same masks on raw and dev, applied to everyone rather than to analyst.
# A policy can only name a function in its own catalog, so each catalog has a
# governance schema whose functions dbt's prod build creates; every copy reads
# the one salt in prod, so a value hashes alike in all three catalogs.
#
# TO is account users here because nothing reaches raw or dev without a grant
# that is narrower than analyst, and a principal outside the role chain (a
# service principal with its own grant) must be masked too. EXCEPT is the clear
# readers: pii_viewer and the transformer nested in it, and data-engineers until
# a pii_viewer switch works for dbt development runs, as on prod. Raw adds the
# loaders, since a loader masked on the table it merges into would match on
# hashed keys and insert duplicates.
locals {
  enforced_catalogs = {
    raw = databricks_catalog.raw.name
    dev = databricks_catalog.dev.name
  }

  enforced_policy_except = {
    raw = concat(local.policy_except_principals, [
      databricks_group.role_ingestor.display_name,
      ], [
      for k, _ in local.raw_sources : databricks_group.raw_source_ingestor[k].display_name
    ])
    dev = local.policy_except_principals
  }

  enforced_column_masks = merge([
    for cat_key, _ in local.enforced_catalogs : {
      for policy_key, policy in local.column_mask_policies :
      "${cat_key}.${policy_key}" => merge(policy, { catalog = cat_key, name = policy_key })
    }
  ]...)

  # Off for raw until a tag job stamps classified=true on raw tables: none
  # carries it today, so the filter would empty every raw table and every prod
  # view over one. dev tables are dbt-built and classified by propagation.
  closed_until_classified_enabled = {
    raw = false
    dev = true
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
}

# Mirrors the prod governance grants. EXECUTE goes to account users, not just
# analyst, because the policies here apply to account users and a masked reader
# outside analyst still has to run the mask. The function body is no secret.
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

  grant {
    principal  = data.databricks_service_principal.github_action.application_id
    privileges = ["EXECUTE"]
  }
}

resource "databricks_policy_info" "enforced_mask_columns" {
  for_each = local.enforced_column_masks

  on_securable_type     = "CATALOG"
  on_securable_fullname = local.enforced_catalogs[each.value.catalog]
  name                  = each.value.name
  comment               = each.value.comment

  policy_type        = "POLICY_TYPE_COLUMN_MASK"
  for_securable_type = "TABLE"
  to_principals      = [data.databricks_group.account_users.display_name]
  except_principals  = local.enforced_policy_except[each.value.catalog]

  match_columns = [{
    condition = each.value.condition
    alias     = "c"
  }]

  column_mask = {
    function_name = "${local.enforced_catalogs[each.value.catalog]}.governance.${each.value.function_name}"
    on_column     = "c"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_raw,
    databricks_grants.catalog_dev,
    databricks_grants.enforced_governance,
  ]
}

resource "databricks_policy_info" "enforced_closed_until_classified" {
  for_each = { for k, v in local.enforced_catalogs : k => v if local.closed_until_classified_enabled[k] }

  on_securable_type     = "CATALOG"
  on_securable_fullname = each.value
  name                  = "closed_until_classified"
  comment               = "A table returns no rows until it carries classified=true."

  policy_type        = "POLICY_TYPE_ROW_FILTER"
  for_securable_type = "TABLE"
  to_principals      = [data.databricks_group.account_users.display_name]
  except_principals  = local.enforced_policy_except[each.key]

  when_condition = "not has_tag_value('classified', 'true')"

  row_filter = {
    function_name = "${each.value}.governance.no_rows"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_raw,
    databricks_grants.catalog_dev,
    databricks_grants.enforced_governance,
  ]
}
