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

# Created by the Amplitude Lakeflow Connect pipeline; imported to hand it to
# ingestor, since a console-created schema is owned by whoever created it.
import {
  to = databricks_schema.raw_amplitude
  id = "raw.amplitude"
}

resource "databricks_schema" "raw_amplitude" {
  catalog_name = databricks_catalog.raw.name
  name         = "amplitude"
  owner        = databricks_group.role_ingestor.display_name
  comment      = "Amplitude events and reference tables, written by the Amplitude ingestion pipeline"

  properties = {
    managed_by = "terraform"
    purpose    = "raw_source"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [databricks_grants.catalog_raw]
}

# Created by the HubSpot Lakeflow Connect pipeline's first load on 2026-11-30;
# imported so its owner lives in Terraform rather than in a hand-run `alter
# schema`, as raw.amplitude above. The comment and properties are a deliberate
# in-place update: the schema was hand-created with a different comment.
import {
  to = databricks_schema.raw_hubspot
  id = "raw.hubspot"
}

resource "databricks_schema" "raw_hubspot" {
  catalog_name = databricks_catalog.raw.name
  name         = "hubspot"
  owner        = databricks_group.role_ingestor.display_name
  comment      = "HubSpot tables from the Lakeflow Connect pipeline, plus the companion loader's landing tables"

  properties = {
    managed_by = "terraform"
    purpose    = "raw_source"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [databricks_grants.catalog_raw]
}
