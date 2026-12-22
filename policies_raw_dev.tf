# The same masks on raw and dev, applied to everyone rather than to analyst.
# They name the prod governance functions: a policy may use a function in
# another catalog, and the reader needs no grant on it, so one copy of each
# function serves all three catalogs and a value hashes alike in every one.
#
# TO is account users here because nothing reaches raw or dev without a grant
# that is narrower than analyst, and a principal outside the role chain (a
# service principal with its own grant) must be masked too. EXCEPT is the clear
# readers: pii_viewer and the transformer nested in it. Unlike prod, there is no
# data-engineers exemption: an engineer reads raw and dev in the clear only by
# elevating to pii_viewer. Raw adds the loaders, since a loader masked on the
# table it merges into would match on hashed keys and insert duplicates.
locals {
  enforced_catalogs = {
    raw = databricks_catalog.raw.name
    dev = databricks_catalog.dev.name
  }

  enforced_clear_readers = [databricks_group.role_pii_viewer.display_name]

  enforced_policy_except = {
    raw = concat(local.enforced_clear_readers, [
      databricks_group.role_ingestor.display_name,
      ], [
      for k, _ in local.raw_sources : databricks_group.raw_source_ingestor[k].display_name
    ])
    dev = local.enforced_clear_readers
  }

  # The row filter's exceptions are not the masks'. Grafana's ingest_observer
  # reads only the CDC event logs, which no source declares and no tag job
  # classifies, so it must read them unclassified. It holds SELECT on nothing
  # else in raw, and stays masked like everyone else.
  enforced_row_filter_except = {
    raw = concat(local.enforced_policy_except["raw"], [databricks_group.role_ingest_observer.display_name])
    dev = local.enforced_policy_except["dev"]
  }

  enforced_column_masks = merge([
    for cat_key, _ in local.enforced_catalogs : {
      for policy_key, policy in local.column_mask_policies :
      "${cat_key}.${policy_key}" => merge(policy, { catalog = cat_key, name = policy_key })
    }
  ]...)

  # Raw was classified by the prod dbt hook in gp-data-platform before this went
  # on (all 193 declared raw tables carry classified=true). Both go on together:
  # a dev model over raw only inherits classified from raw, so it would read as
  # empty while raw is unclassified. A raw table a loader later drops and
  # recreates stays empty for masked readers until the next prod build re-tags
  # it; that fails closed.
  closed_until_classified_enabled = {
    raw = true
    dev = true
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
    function_name = "${databricks_catalog.main.name}.${databricks_schema.governance.name}.${each.value.function_name}"
    on_column     = "c"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_raw,
    databricks_grants.catalog_dev,
    databricks_grants.governance,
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
  except_principals  = local.enforced_row_filter_except[each.key]

  when_condition = "not has_tag_value('classified', 'true')"

  row_filter = {
    function_name = "${databricks_catalog.main.name}.${databricks_schema.governance.name}.no_rows"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_raw,
    databricks_grants.catalog_dev,
    databricks_grants.governance,
  ]
}
