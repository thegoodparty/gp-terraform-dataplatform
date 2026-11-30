# =============================================================================
# Unity Catalog Managed Volumes
# =============================================================================

# Existing prod volume — imported into state
resource "databricks_volume" "dbt_object_storage" {
  name         = "object_storage"
  catalog_name = databricks_catalog.main.name
  schema_name  = "dbt"
  volume_type  = "MANAGED"
  owner        = data.databricks_service_principal.dbt_cloud.application_id

  lifecycle {
    prevent_destroy = true
    ignore_changes  = all
  }
}

# Staging volume for dbt Cloud staging environment
resource "databricks_volume" "dbt_staging_object_storage" {
  name         = "object_storage"
  catalog_name = databricks_catalog.main.name
  schema_name  = databricks_schema.dbt_staging.name
  volume_type  = "MANAGED"
  comment      = "Object storage volume for dbt Cloud staging environment"

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [databricks_grants.dbt_staging_schema]
}

# Wheels the prod dbt build installs as Python UDF dependencies. A UDF installs
# its dependencies at execution time, so pointing it at pypi.org makes the build
# fail on any reset connection; these files are read from storage instead.
resource "databricks_volume" "dbt_packages" {
  name         = "packages"
  catalog_name = databricks_catalog.main.name
  schema_name  = "dbt"
  volume_type  = "MANAGED"

  lifecycle {
    prevent_destroy = true
  }
}

# Files are uploaded at apply time, so the volume has to exist first.
resource "databricks_file" "nameparser_wheel" {
  source = "${path.module}/packages/nameparser-2.8.2-py3-none-any.whl"
  path   = "${databricks_volume.dbt_packages.volume_path}/nameparser-2.8.2-py3-none-any.whl"
}

resource "databricks_file" "unidecode_wheel" {
  source = "${path.module}/packages/Unidecode-1.4.0-py3-none-any.whl"
  path   = "${databricks_volume.dbt_packages.volume_path}/Unidecode-1.4.0-py3-none-any.whl"
}

# =============================================================================
# Volume Grants
# =============================================================================

# Grants on prod dbt.object_storage volume (no existing direct grants to import)
resource "databricks_grants" "dbt_object_storage_volume" {
  volume = databricks_volume.dbt_object_storage.id

  grant {
    principal  = data.databricks_service_principal.dbt_cloud.application_id
    privileges = ["READ_VOLUME", "WRITE_VOLUME"]
  }
}

# Grants on staging dbt_staging.object_storage volume
resource "databricks_grants" "dbt_staging_object_storage_volume" {
  volume = databricks_volume.dbt_staging_object_storage.id

  grant {
    principal  = databricks_service_principal.dbt_cloud_staging.application_id
    privileges = ["READ_VOLUME", "WRITE_VOLUME"]
  }
}

# Grants on the dbt.packages wheel volume. Authoritative: nothing else grants on
# it. dbt_cloud creates the two catalogue functions and installs their
# dependencies; data-engineers build the same two models in their own schemas.
# Callers need nothing here, because both functions pin environment_version 6.
resource "databricks_grants" "dbt_packages_volume" {
  volume = databricks_volume.dbt_packages.id

  grant {
    principal  = data.databricks_service_principal.dbt_cloud.application_id
    privileges = ["READ_VOLUME"]
  }

  grant {
    principal  = data.databricks_group.data_engineers.display_name
    privileges = ["READ_VOLUME"]
  }
}
