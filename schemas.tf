# Zapier exports schema for data exported to Zapier integrations
resource "databricks_schema" "exports_zapier" {
  catalog_name = databricks_catalog.main.name
  name         = "exports_zapier"
  comment      = "Schema for data exported to Zapier integrations"

  properties = {
    managed_by = "terraform"
    purpose    = "exports"
  }

  lifecycle {
    prevent_destroy = true
  }

  # Wait for catalog grants (including CREATE_SCHEMA for github-action SP)
  depends_on = [databricks_grants.catalog_main]
}

# dbt Cloud staging schema for the staging deployment environment
resource "databricks_schema" "dbt_staging" {
  catalog_name = databricks_catalog.main.name
  name         = "dbt_staging"
  comment      = "Schema for dbt Cloud staging environment"

  properties = {
    managed_by = "terraform"
    purpose    = "dbt_staging"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [databricks_grants.catalog_main]
}

# exising model_predictions schema, now under terraform management
import {
  to = databricks_schema.model_predictions
  id = "goodparty_data_catalog.model_predictions"
}

resource "databricks_schema" "model_predictions" {
  catalog_name = databricks_catalog.main.name
  name         = "model_predictions"
  comment      = "Schema for ML model registration and prediction outputs"

  properties = {
    managed_by = "terraform"
    purpose    = "models"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [databricks_grants.catalog_main]
}

# Standalone on purpose (not a config/marts.yaml mart): a send log, not a queryable mart.
resource "databricks_schema" "reverse_etl" {
  catalog_name = databricks_catalog.main.name
  name         = "reverse_etl"
  comment      = "Reverse-ETL send-log tables, created and owned by the reverse-ETL job (one per flow). Not a mart and not in any shared-marts rollup; read access rides the catalog-level grants."

  properties = {
    managed_by = "terraform"
    purpose    = "reverse_etl"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [databricks_grants.catalog_main]
}

# Dynamic mart schemas from YAML configuration
resource "databricks_schema" "marts" {
  for_each = local.marts_map

  catalog_name = databricks_catalog.main.name
  name         = "mart_${each.key}"
  comment      = each.value.description

  properties = {
    managed_by = "terraform"
    purpose    = "mart"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# raw.<source> schemas are in raw_sources.tf, one per source.

# The shared scratch schema on dev: people build here without owning a schema,
# and without a schema per person to clean up. staff owns it and can create
# tables, volumes and functions; every member reads and writes every object in
# it through the schema grants below. A column carrying a `sensitive` tag is
# still masked; an untagged column is open, as it is anywhere else.
resource "databricks_schema" "sandbox" {
  catalog_name = databricks_catalog.dev.name
  name         = "sandbox"
  owner        = databricks_group.staff.display_name
  comment      = "Shared scratch schema for people. Untagged columns are readable here; tagged columns stay masked."

  properties = {
    managed_by = "terraform"
    purpose    = "sandbox"
  }

  lifecycle {
    prevent_destroy = true
  }

  # staff is an account-level group; it can only own the schema once the
  # workspace assignment exists, and the reference to the group orders nothing.
  depends_on = [
    databricks_grants.catalog_dev,
    databricks_mws_permission_assignment.staff,
  ]
}

# The schema is owned by staff, so members already hold every privilege on it.
# These grants make that explicit, and cover the tables a member creates, which
# that member owns rather than the group: without them only the creator could
# read or modify their own table.
resource "databricks_grants" "sandbox_schema" {
  schema = databricks_schema.sandbox.id

  grant {
    principal = databricks_group.staff.display_name
    privileges = [
      "USE_SCHEMA",
      "SELECT",
      "MODIFY",
      "CREATE_TABLE",
      "CREATE_VOLUME",
      "CREATE_FUNCTION",
      "CREATE_MODEL",
      "READ_VOLUME",
      "WRITE_VOLUME",
      "EXECUTE",
    ]
  }
}
