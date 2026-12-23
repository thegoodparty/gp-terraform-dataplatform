# The analyst masking policies. Four per catalog: identifiers hashed,
# confidential values nulled, person-bearing keys of JSON blobs hidden, and every
# table nobody has classified closed.
#
# The function bodies live in gp-data-platform and are built by dbt, not here. A
# policy that names a missing function fails to create, and a function or
# governed tag dropped while a policy still references it fails every query in
# the policy's scope. So the functions, the salt row and the tags all have to
# exist before a Deploy runs this file, and README carries that order.
#
# TO is the analyst group and nothing else. The four higher roles are nested
# inside it, so analyst's reach is all five, and EXCEPT takes pii_viewer back
# out, with transformer and admin nested inside it. ingestor is nested in
# analyst only, so it reads the marts masked. The members of `admin group` sit
# in ingestor to set up ingestion pipelines, so they read the marts masked too,
# apart from the ones who are also data engineers and so excepted below, or who
# are in the admin role.
#
# ingestor is deliberately absent from EXCEPT: it would be exempt from the masks
# on the marts too. Its exemption is raw-only, in policies_raw_dev.tf.
locals {
  column_mask_policies = {
    mask_identifier = {
      comment       = "Hash every column tagged sensitive=identifier, unless it carries the open tag."
      condition     = "has_tag_value('sensitive', 'identifier') and not has_tag('open')"
      function_name = "pseudonym"
    }
    mask_confidential = {
      comment       = "Null every column tagged sensitive=confidential, unless it carries the open tag."
      condition     = "has_tag_value('sensitive', 'confidential') and not has_tag('open')"
      function_name = "redact"
    }
    mask_confidential_keys = {
      comment       = "In a JSON blob tagged sensitive=confidential_keys, hash the identifier keys and null the confidential keys, leaving the rest readable."
      condition     = "has_tag_value('sensitive', 'confidential_keys') and not has_tag('open')"
      function_name = "redact_keys_variant"
    }
  }

  # Data engineers build and debug dbt as themselves, and the masks blank the
  # sources those builds read. Drop them from here once a pii_viewer switch
  # works for dbt development runs.
  policy_except_principals = [
    databricks_group.role_pii_viewer.display_name,
    data.databricks_group.data_engineers.display_name,
  ]
}

resource "databricks_policy_info" "mask_columns" {
  for_each = local.column_mask_policies

  on_securable_type     = "CATALOG"
  on_securable_fullname = databricks_catalog.main.name
  name                  = each.key
  comment               = each.value.comment

  policy_type        = "POLICY_TYPE_COLUMN_MASK"
  for_securable_type = "TABLE"
  to_principals      = [databricks_group.role_analyst.display_name]
  except_principals  = local.policy_except_principals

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

  # Creating a policy needs MANAGE on the securable and EXECUTE on the function,
  # and neither appears in the arguments above, so Terraform sees no dependency
  # of its own and is free to create the policies alongside the grant changes.
  depends_on = [
    databricks_grants.catalog_main,
    databricks_grants.governance,
  ]
}

# The row filter, on the table tag rather than on a column. A table with no
# classified tag returns no rows, so a new source lands closed and a table dbt
# just built stays closed until its tags propagate.
resource "databricks_policy_info" "closed_until_classified" {
  on_securable_type     = "CATALOG"
  on_securable_fullname = databricks_catalog.main.name
  name                  = "closed_until_classified"
  comment               = "A table returns no rows until it carries classified=true."

  policy_type        = "POLICY_TYPE_ROW_FILTER"
  for_securable_type = "TABLE"
  to_principals      = [databricks_group.role_analyst.display_name]
  except_principals  = local.policy_except_principals

  when_condition = "not has_tag_value('classified', 'true')"

  row_filter = {
    function_name = "${databricks_catalog.main.name}.${databricks_schema.governance.name}.no_rows"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [
    databricks_grants.catalog_main,
    databricks_grants.governance,
  ]
}
