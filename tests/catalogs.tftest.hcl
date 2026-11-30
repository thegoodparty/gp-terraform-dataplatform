# The raw and dev catalogs, planned against mocked providers. These assert the
# shape of the two catalogs and the grants that are the whole point of them:
# raw holds every loader's output and is unreadable by analyst, and dev holds
# personal and CI work under the roles that may write it. A mistaken grant here
# is a data exposure that no other check in this repo would catch, and a plan
# against the real workspace cannot be run from a pull request.

mock_provider "databricks" {
  mock_data "databricks_service_principal" {
    defaults = {
      id               = "1234567890"
      application_id   = "00000000-0000-0000-0000-000000000001"
      acl_principal_id = "00000000-0000-0000-0000-000000000001"
    }
  }
  mock_data "databricks_group" {
    defaults = {
      id = "1234567890"
    }
  }
  mock_data "databricks_sql_warehouse" {
    defaults = {
      id = "abcdef1234567890"
    }
  }
  mock_data "databricks_external_location" {
    defaults = {
      id = "db_s3_external_databricks-s3-ingest-dbca4"
    }
  }
  mock_data "databricks_current_user" {
    defaults = {
      id = "1234567890"
    }
  }
  mock_data "databricks_metastore" {
    defaults = {
      id = "1234567890"
    }
  }
}

mock_provider "databricks" {
  alias = "account"
  mock_data "databricks_service_principal" {
    defaults = {
      id               = "1234567890"
      application_id   = "00000000-0000-0000-0000-000000000001"
      acl_principal_id = "00000000-0000-0000-0000-000000000001"
    }
  }
  mock_data "databricks_group" {
    defaults = {
      id = "1234567890"
    }
  }
  mock_data "databricks_user" {
    defaults = {
      id = "1234567890"
    }
  }
}

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
  mock_data "aws_region" {
    defaults = {
      region = "us-west-1"
    }
  }
}

mock_provider "astro" {}


# Fixed so the membership test can compare ids at plan time.
override_resource {
  target          = databricks_group.role_ingestor
  override_during = plan
  values = {
    id = "2222222222"
  }
}

override_resource {
  target          = databricks_group.hubspot_ingestor
  override_during = plan
  values = {
    id = "3333333333"
  }
}
override_resource {
  target = databricks_sql_endpoint.sigma
}

override_resource {
  target = databricks_schema.model_predictions
}

override_resource {
  target = databricks_schema.raw_amplitude
}

override_resource {
  target = databricks_schema.raw_hubspot
}



variables {
  databricks_account_id             = "00000000-0000-0000-0000-000000000000"
  workspace_id                      = "0000000000000000"
  catalog_storage_bucket            = "s3://example-bucket"
  astro_organization_id             = "org_test"
  astro_contact_emails              = ["alerts@example.com"]
  gp_api_mirror_notification_emails = ["alerts@example.com"]
  astro_workload_external_ids       = { dev = "anon-dev", prod = "anon-prod" }
}

run "raw_carries_a_terraformed_catalog_with_its_own_storage" {
  command = plan

  assert {
    condition     = databricks_catalog.raw.name == "raw"
    error_message = "The loader catalog must be named raw."
  }

  assert {
    condition     = databricks_catalog.raw.storage_root == "s3://example-bucket/raw"
    error_message = "raw must have its own storage root, or its tables land in the prod bucket."
  }

  assert {
    condition     = databricks_catalog.dev.name == "dev"
    error_message = "The personal and CI catalog must be named dev."
  }

  assert {
    condition     = databricks_catalog.dev.storage_root == "s3://example-bucket/dev"
    error_message = "dev must have its own storage root, or its tables land in the prod bucket."
  }
}

run "analyst_cannot_reach_raw" {
  command = plan

  assert {
    condition     = !contains(keys(local.raw_catalog_grants), "analyst")
    error_message = "analyst must hold nothing on raw. Every masked reader works above it."
  }

  assert {
    condition     = !anytrue([for k, v in local.raw_catalog_grants : v.principal == "account users" || v.principal == "data users"])
    error_message = "The general reader groups must hold nothing on raw; it is where the unmasked values live."
  }

  assert {
    condition     = !anytrue([for k, v in local.raw_catalog_grants : contains(v.privileges, "MANAGE")])
    error_message = "Nothing but Terraform manages raw's grants."
  }
}

run "raw_reads_in_the_clear_for_the_roles_that_must" {
  command = plan

  assert {
    condition = alltrue([
      for role in ["pii_viewer", "transformer", "dbt_cloud"] : contains(local.raw_catalog_grants[role].privileges, "SELECT")
    ])
    error_message = "pii_viewer, transformer and dbt_cloud all read raw in the clear; dbt builds staging from it."
  }

  assert {
    condition     = contains(local.raw_catalog_grants["ingestor"].privileges, "MODIFY")
    error_message = "ingestor writes raw, and MODIFY is what the loaders need."
  }

  assert {
    condition     = !contains(local.raw_catalog_grants["transformer"].privileges, "MODIFY")
    error_message = "transformer reads raw and writes prod; it has no business modifying raw."
  }

  assert {
    condition     = databricks_group_member.admin_group_in_ingestor.member_id == data.databricks_group.admin_group.id && databricks_group_member.admin_group_in_ingestor.group_id == databricks_group.role_ingestor.id
    error_message = "The admin group reaches raw through ingestor, which is how its ingestion pipelines write."
  }

  assert {
    condition     = !anytrue([for k, v in local.raw_catalog_grants : v.principal == data.databricks_group.admin_group.display_name])
    error_message = "The admin group writes raw through ingestor; it must not hold raw grants of its own."
  }

  assert {
    condition     = contains(local.raw_catalog_grants["transformer"].privileges, "APPLY_TAG") && databricks_group_member.dbt_cloud_in_transformer.member_id == data.databricks_service_principal.dbt_cloud.id
    error_message = "The prod build tags raw sources as dbt_cloud through transformer, so transformer needs APPLY_TAG and dbt_cloud must be in it."
  }
}

run "dev_holds_personal_and_ci_work" {
  command = plan

  assert {
    condition     = contains(local.dev_catalog_grants["analyst"].privileges, "CREATE_SCHEMA")
    error_message = "analyst creates the per-user personal schema on dev, and owns it."
  }

  assert {
    condition     = contains(local.dev_catalog_grants["transformer"].privileges, "CREATE_SCHEMA")
    error_message = "transformer creates the ci_<pr> schemas on dev."
  }

  assert {
    condition     = !contains(local.dev_catalog_grants["pii_viewer"].privileges, "CREATE_SCHEMA")
    error_message = "pii_<user> schemas are created by transformer; pii_viewer is a read role and needs no schema creation."
  }

  # Creating a schema does not let you use it, and analyst has to use the one it
  # creates on its own first run.
  assert {
    condition     = contains(local.dev_catalog_grants["analyst"].privileges, "USE_SCHEMA")
    error_message = "analyst must be able to use the personal schema it creates, or its first build fails."
  }

  # The ci_<pr> schemas are built and owned by dbt_cloud, which is the dbt
  # builder. github-action is read-only here, so granting it write would widen
  # what PR-triggered code can do for no reason.
  assert {
    condition = contains(local.dev_catalog_grants["dbt_cloud"].privileges, "CREATE_SCHEMA") && contains(
      local.dev_catalog_grants["dbt_cloud"].privileges, "CREATE_TABLE"
    )
    error_message = "dbt_cloud builds and owns the ci_<pr> schemas on dev."
  }

  assert {
    condition     = !contains(local.dev_catalog_grants["github_action"].privileges, "CREATE_TABLE")
    error_message = "github-action builds no dbt relation; it must not be able to write on dev."
  }

  assert {
    condition     = contains(local.dev_catalog_grants["dbt_cloud"].privileges, "CREATE_TABLE")
    error_message = "dbt Cloud materializes dev relations itself."
  }
}

run "ingestion_pipelines_run_as_ingestor" {
  command = plan

  assert {
    condition     = databricks_schema.raw_amplitude.owner == "ingestor"
    error_message = "raw.amplitude is owned by ingestor, not by whoever created it in the console."
  }

  assert {
    condition     = contains(local.metastore_grants["ingestor"].privileges, "CREATE_EXTERNAL_METADATA")
    error_message = "Pipelines running as ingestor need CREATE_EXTERNAL_METADATA to record source lineage."
  }

  # The metastore grants are authoritative, so dropping one of these revokes it.
  assert {
    condition = length(setsubtract(
      ["workspace_admins_goodparty", "workspace_admins_workspace", "workspace_admins_databricks_system_workspace", "account_users"],
      keys(local.metastore_grants)
    )) == 0
    error_message = "The metastore's pre-existing grants must stay listed, or apply revokes them."
  }
}

run "the_hubspot_loader_reaches_raw_hubspot_and_no_further" {
  command = plan

  assert {
    condition     = databricks_schema.raw_hubspot.owner == "ingestor"
    error_message = "raw.hubspot is owned by ingestor, not by whoever created it in the console."
  }

  # Exactly two privileges, in both directions: anything more inherits to every table in
  # raw.hubspot (contacts and emails included), and anything less means the loader cannot
  # create its landing tables or reach the schema at all.
  assert {
    condition     = toset(databricks_grant.raw_hubspot_hubspot_ingestor.privileges) == toset(["USE_SCHEMA", "CREATE_TABLE"])
    error_message = "The loader's schema grant must be exactly USE_SCHEMA and CREATE_TABLE: more inherits to every table, less stops it creating or reaching its tables."
  }

  assert {
    condition     = !contains(databricks_grant.raw_hubspot_hubspot_ingestor.privileges, "SELECT") && !contains(databricks_grant.raw_hubspot_hubspot_ingestor.privileges, "MODIFY")
    error_message = "The loader owns the tables it creates, so it needs neither SELECT nor MODIFY on them."
  }

  # USE_SCHEMA at catalog level would reach every raw schema, raw.amplitude included.
  assert {
    condition     = contains(local.raw_catalog_grants["hubspot_ingestor"].privileges, "USE_CATALOG") && !contains(local.raw_catalog_grants["hubspot_ingestor"].privileges, "USE_SCHEMA")
    error_message = "The loader holds USE_CATALOG only on raw; catalog-level USE_SCHEMA reaches every raw schema."
  }

  assert {
    condition     = !contains(local.raw_catalog_grants["hubspot_ingestor"].privileges, "CREATE_SCHEMA")
    error_message = "The loader must not create schemas on raw; it writes inside raw.hubspot only."
  }

  # The activity reads are the four tables the worklist query uses.
  assert {
    condition = toset(keys(databricks_grant.raw_hubspot_activity_select)) == toset(["calls", "meetings", "notes", "tasks"])
    error_message = "The loader reads the four activity tables and nothing else."
  }

  # The membership names the HubSpot group and not the shared ingestor, which is
  # the whole point of a per-source principal. Both ids are fixed above so this
  # compares at plan time.
  assert {
    condition     = databricks_group_member.hubspot_loader.group_id == "3333333333"
    error_message = "The HubSpot loader is a per-source principal; it must join hubspot_ingestor, never the shared ingestor."
  }
}

run "ingestor_may_use_the_hubspot_connection" {
  command = plan

  assert {
    condition     = databricks_grant.hubspot_lakeflow_connection.foreign_connection == "hubspot_lakeflow"
    error_message = "The HubSpot pipeline runs as ingestor and reads the hubspot_lakeflow connection."
  }

  assert {
    condition     = databricks_grant.hubspot_lakeflow_connection.principal == databricks_group.role_ingestor.display_name
    error_message = "The grant belongs to the ingestor role, not to a person or a dedicated principal."
  }

  assert {
    condition     = databricks_grant.hubspot_lakeflow_connection.privileges == toset(["USE_CONNECTION"])
    error_message = "USE_CONNECTION and nothing else: the pipeline uses the connection, it does not administer it."
  }
}
