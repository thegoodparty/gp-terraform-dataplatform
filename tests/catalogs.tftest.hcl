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
  target = databricks_sql_endpoint.sigma
}

override_resource {
  target = databricks_schema.model_predictions
}

override_resource {
  target = databricks_schema.raw_amplitude
}



variables {
  databricks_account_id          = "00000000-0000-0000-0000-000000000000"
  workspace_id                   = "0000000000000000"
  catalog_storage_bucket         = "s3://example-bucket"
  astro_organization_id          = "org_test"
  astro_contact_emails           = ["alerts@example.com"]
  gp_api_cdc_notification_emails = ["alerts@example.com"]
  astro_workload_external_ids    = { dev = "anon-dev", prod = "anon-prod" }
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

run "gp_api_cdc_has_no_pipeline_until_an_env_is_connected" {
  command = plan

  assert {
    condition     = length(databricks_pipeline.gp_api_cdc) == 0
    error_message = "A continuous pipeline starts on creation, so none exists until its slot does."
  }

  assert {
    condition     = length(databricks_grant.gp_api_cdc_connection_ingestor) == 0 && length(databricks_secret_acl.gp_api_cdc_ingestor) == 0
    error_message = "The connection grants and the secret ACL follow the pipeline."
  }

  assert {
    condition     = length(databricks_secret_scope.gp_api_cdc) == 2 && databricks_secret_scope.gp_api_cdc["dev"].name == "gp-api-cdc-dev"
    error_message = "Both secret scopes exist from the start, so the password can be put before the connection is made."
  }
}

run "gp_api_cdc_dev_runs_as_ingestor_into_raw" {
  command = plan

  variables {
    gp_api_cdc_connected_envs = ["dev"]
  }

  assert {
    condition     = length(databricks_pipeline.gp_api_cdc) == 1 && contains(keys(databricks_pipeline.gp_api_cdc), "dev")
    error_message = "Only the connected env gets a pipeline."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].catalog == "raw" && databricks_pipeline.gp_api_cdc["dev"].schema == "gp_api_dev"
    error_message = "Dev lands in raw.gp_api_dev."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].run_as[0].group_name == "ingestor"
    error_message = "The pipeline runs as ingestor, whose raw grants decide who reads the tables."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].serverless && databricks_pipeline.gp_api_cdc["dev"].continuous
    error_message = "Serverless and continuous by default."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].ingestion_definition[0].connection_name == "gp_api_cdc_dev" && databricks_pipeline.gp_api_cdc["dev"].ingestion_definition[0].connector_type == "CDC"
    error_message = "The pipeline reads the gp_api_cdc_<env> connection as an integrated CDC pipeline."
  }

  assert {
    condition     = databricks_grant.gp_api_cdc_connection_ingestor["dev"].principal == databricks_group.role_ingestor.display_name && databricks_grant.gp_api_cdc_connection_ingestor["dev"].privileges == toset(["USE_CONNECTION"])
    error_message = "ingestor may use the connection and nothing more."
  }

  assert {
    condition     = databricks_secret_acl.gp_api_cdc_ingestor["dev"].permission == "READ"
    error_message = "ingestor reads the scope that holds the Postgres password."
  }
}

run "gp_api_cdc_excludes_the_secret_columns" {
  command = plan

  variables {
    gp_api_cdc_connected_envs = ["dev", "prod"]
  }

  assert {
    condition = local.gp_api_cdc_excluded_columns == {
      user                  = ["password", "password_reset_token"]
      peerly_phone_list     = ["token"]
      outreach_email_sender = ["pending_forward_token_hash"]
    }
    error_message = "The excluded columns are the four secrets listed in the plan; a change here must be deliberate."
  }

  # One schema object for public, then one table object per secret table.
  assert {
    condition     = length(databricks_pipeline.gp_api_cdc["prod"].ingestion_definition[0].objects) == 4
    error_message = "One schema object and three table objects, one per table with a secret column."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["prod"].schema == "gp_api"
    error_message = "Prod lands in raw.gp_api."
  }
}
