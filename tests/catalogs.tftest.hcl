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


# Fixed so the airflow membership test can compare ids at plan time.
override_resource {
  target          = databricks_service_principal.airflow["airflow"]
  override_during = plan
  values          = { id = "6666666601" }
}
override_resource {
  target          = databricks_service_principal.airflow["airflow_dev"]
  override_during = plan
  values          = { id = "6666666602" }
}
override_resource {
  target          = databricks_group.role_pii_viewer
  override_during = plan
  values          = { id = "7777777777", display_name = "pii_viewer" }
}

# Fixed so the membership test can compare ids at plan time.
override_resource {
  target          = databricks_group.role_ingestor
  override_during = plan
  values = {
    id = "2222222222"
  }
}

override_resource {
  target          = databricks_group.role_admin
  override_during = plan
  values = {
    id = "5555555555"
  }
}

override_resource {
  target          = databricks_group.raw_source_ingestor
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
  target = databricks_schema.raw_source
}

override_resource {
  target          = databricks_service_principal.raw_source_loader
  override_during = plan
  values = {
    id             = "4444444444"
    application_id = "00000000-0000-0000-0000-00000000aaaa"
  }
}

override_resource {
  target = databricks_pipeline.hubspot_lakeflow
}

override_resource {
  target = databricks_pipeline.amplitude
}

override_resource {
  target = databricks_job.amplitude
}

override_resource {
  target = databricks_entity_tag_assignment.pseudonym_salt_classified
}

override_resource {
  target = databricks_job.hubspot_lakeflow
}

# Distinct ids for the two gp-api loaders, so a test can tell which loader an
# env is wired to. The block above gives every other loader the same id.
override_resource {
  target          = databricks_service_principal.raw_source_loader["gp_api_dev"]
  override_during = plan
  values = {
    id             = "4444444445"
    application_id = "00000000-0000-0000-0000-00000000dddd"
  }
}

override_resource {
  target          = databricks_service_principal.raw_source_loader["gp_api"]
  override_during = plan
  values = {
    id             = "4444444446"
    application_id = "00000000-0000-0000-0000-00000000eeee"
  }
}

variables {
  databricks_account_id           = "00000000-0000-0000-0000-000000000000"
  workspace_id                    = "0000000000000000"
  catalog_storage_bucket          = "s3://example-bucket"
  astro_organization_id           = "org_test"
  data_engineering_contact_emails = ["alerts@example.com"]
  astro_workload_external_ids     = { dev = "anon-dev", prod = "anon-prod" }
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

run "each_raw_source_has_one_writer_and_reaches_no_further" {
  command = plan

  assert {
    condition     = alltrue([for k, sch in databricks_schema.raw_source : sch.owner == "${k}_ingestor"])
    error_message = "raw.<source> is owned by <source>_ingestor, its only writer."
  }

  assert {
    condition     = alltrue([for k, sp in databricks_service_principal.raw_source_loader : sp.display_name == "sp_${k}_loader"])
    error_message = "Each source's loader is named sp_<source>_loader."
  }

  # The group ids are fixed above, so this compares at plan time: each loader
  # joins its own source's role, never the shared ingestor.
  assert {
    condition     = alltrue([for m in databricks_group_member.raw_source_loader : m.group_id == "3333333333"])
    error_message = "A source's loader joins <source>_ingestor, never the shared ingestor."
  }

  # USE_SCHEMA at catalog level would reach every raw schema; owning its own
  # schema is what carries a source's writes.
  assert {
    condition     = alltrue([for k, _ in local.raw_sources : local.raw_catalog_grants["${k}_ingestor"].privileges == ["USE_CATALOG"]])
    error_message = "A source's role holds USE_CATALOG only on raw."
  }

  # The admin role, reached by elevation, never the standing admin group.
  assert {
    condition     = alltrue([for m in databricks_group_member.admin_in_raw_source_ingestor : m.member_id == "5555555555"])
    error_message = "Admins reach a source's role by elevating to admin; the admin group holds no standing write on raw."
  }

  assert {
    condition     = toset(keys(local.raw_sources)) == toset(["amplitude", "hubspot", "ballotready", "ddhq", "gp_api_dev", "gp_api", "resident_quotes"])
    error_message = "amplitude, hubspot, ballotready, ddhq, gp_api_dev, gp_api and resident_quotes are the per-source schemas; a change here is a new source or a removed one."
  }
}

run "the_ballotready_read_path_is_read_only_and_reaches_one_identity" {
  command = plan

  assert {
    condition     = databricks_external_location.ballotready.read_only && databricks_storage_credential.ballotready.read_only
    error_message = "Both the credential and the location are read-only. A location defaults to read-write, so the flag is needed on each."
  }

  # The admin role is nested in every <source>_ingestor, so a group grant would
  # also let elevated admin sessions read the delivered files. The length check is
  # in the same condition so an empty grant set cannot pass vacuously.
  assert {
    condition = length(databricks_grants.ballotready_external_location.grant) == 1 && alltrue([
      for g in databricks_grants.ballotready_external_location.grant :
      g.principal == databricks_service_principal.raw_source_loader["ballotready"].application_id && toset(g.privileges) == toset(["READ_FILES"])
    ])
    error_message = "READ_FILES goes to sp_ballotready_loader alone, and to nothing else."
  }
}

run "the_hubspot_pipeline_runs_as_its_loader" {
  command = plan

  assert {
    condition     = databricks_job.hubspot_lakeflow.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["hubspot"].application_id
    error_message = "The job that starts the HubSpot pipeline runs as the loader, not as a person."
  }

  assert {
    condition     = [for a in databricks_permissions.hubspot_lakeflow_job.access_control : a.permission_level if a.service_principal_name == data.databricks_service_principal.github_action.application_id] == ["IS_OWNER"]
    error_message = "github-action owns the HubSpot job, not a person."
  }

  assert {
    condition     = databricks_pipeline.hubspot_lakeflow.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["hubspot"].application_id
    error_message = "The HubSpot pipeline runs as sp_hubspot_loader, not as a person or the shared ingestor."
  }

  assert {
    condition     = databricks_pipeline.hubspot_lakeflow.schema == "hubspot" && databricks_pipeline.hubspot_lakeflow.catalog == "raw"
    error_message = "The HubSpot pipeline writes raw.hubspot."
  }

  assert {
    condition     = databricks_grant.hubspot_lakeflow_connection.principal == databricks_service_principal.raw_source_loader["hubspot"].application_id
    error_message = "The connection is granted to the pipeline's run-as identity."
  }

  assert {
    condition     = databricks_grant.hubspot_lakeflow_connection.privileges == toset(["USE_CONNECTION"])
    error_message = "USE_CONNECTION and nothing else: the pipeline uses the connection, it does not administer it."
  }

  assert {
    condition     = contains(local.metastore_grants["hubspot_ingestor"].privileges, "CREATE_EXTERNAL_METADATA")
    error_message = "The HubSpot pipeline needs CREATE_EXTERNAL_METADATA to record source lineage."
  }
}

run "gp_api_cdc_has_no_pipeline_until_an_env_is_connected" {
  command = plan

  variables {
    gp_api_cdc_connected_envs = []
  }

  assert {
    condition     = length(databricks_pipeline.gp_api_cdc) == 0
    error_message = "A continuous pipeline starts on creation, so none exists until its slot does."
  }

  assert {
    condition     = length(databricks_grant.gp_api_cdc_connection_loader) == 0 && length(databricks_secret_acl.gp_api_cdc_loader) == 0
    error_message = "The connection grants and the secret ACL follow the pipeline."
  }

  assert {
    condition     = length(databricks_secret_scope.gp_api_cdc) == 2 && databricks_secret_scope.gp_api_cdc["dev"].name == "gp-api-cdc-dev"
    error_message = "Both secret scopes exist from the start, so the password can be put before the connection is made."
  }
}

run "gp_api_cdc_dev_runs_as_its_own_loader_into_raw" {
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
    condition     = databricks_pipeline.gp_api_cdc["dev"].run_as[0].service_principal_name == "00000000-0000-0000-0000-00000000dddd" && databricks_pipeline.gp_api_cdc["dev"].run_as[0].group_name == null
    error_message = "The dev pipeline runs as sp_gp_api_dev_loader, not as the shared ingestor."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].serverless && databricks_pipeline.gp_api_cdc["dev"].continuous
    error_message = "Serverless and continuous by default."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].ingestion_definition[0].connection_name == "gp_api_cdc_dev" && databricks_pipeline.gp_api_cdc["dev"].ingestion_definition[0].connector_type == "CDC"
    error_message = "The pipeline reads the gp_api_cdc_<env> connection as an integrated CDC pipeline."
  }

  # Databricks stores POSTGRESQL on a Postgres CDC pipeline whether or not the
  # config says so; leaving it out makes every plan try to clear it.
  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].ingestion_definition[0].source_type == "POSTGRESQL"
    error_message = "Declare source_type POSTGRESQL, or every plan shows a change to the live pipeline."
  }

  assert {
    condition     = databricks_grant.gp_api_cdc_connection_loader["dev"].principal == "00000000-0000-0000-0000-00000000dddd" && databricks_grant.gp_api_cdc_connection_loader["dev"].privileges == toset(["USE_CONNECTION"])
    error_message = "Only the dev loader may use the dev connection, and nothing more."
  }

  assert {
    condition     = databricks_secret_acl.gp_api_cdc_loader["dev"].principal == "00000000-0000-0000-0000-00000000dddd" && databricks_secret_acl.gp_api_cdc_loader["dev"].permission == "READ"
    error_message = "The dev loader reads the scope that holds the Postgres password."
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

  # A table object's table_configuration replaces the pipeline-level one, so
  # each must carry the auto full refresh policy or a column change stops it.
  assert {
    condition = alltrue([
      for o in databricks_pipeline.gp_api_cdc["prod"].ingestion_definition[0].objects :
      o.table[0].table_configuration[0].auto_full_refresh_policy[0].enabled
      if length(o.table) > 0
    ])
    error_message = "Every table object must repeat the auto full refresh policy."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["prod"].ingestion_definition[0].table_configuration[0].auto_full_refresh_policy[0].enabled
    error_message = "The pipeline-level auto full refresh policy is on."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["prod"].schema == "gp_api"
    error_message = "Prod lands in raw.gp_api."
  }

  assert {
    condition     = databricks_pipeline.gp_api_cdc["prod"].run_as[0].service_principal_name == "00000000-0000-0000-0000-00000000eeee"
    error_message = "The prod pipeline runs as sp_gp_api_loader."
  }

  assert {
    condition     = databricks_grant.gp_api_cdc_connection_loader["prod"].principal == "00000000-0000-0000-0000-00000000eeee" && databricks_secret_acl.gp_api_cdc_loader["prod"].principal == "00000000-0000-0000-0000-00000000eeee"
    error_message = "Only the prod loader may use the prod connection and read the prod scope."
  }

  # A dev credential must not reach prod, and the reverse.
  assert {
    condition     = databricks_pipeline.gp_api_cdc["dev"].run_as[0].service_principal_name != databricks_pipeline.gp_api_cdc["prod"].run_as[0].service_principal_name
    error_message = "Dev and prod run as different loaders."
  }

  assert {
    condition     = contains(local.metastore_grants["gp_api_dev_ingestor"].privileges, "CREATE_EXTERNAL_METADATA") && contains(local.metastore_grants["gp_api_ingestor"].privileges, "CREATE_EXTERNAL_METADATA")
    error_message = "Each gp-api source's role records the pipeline's source lineage."
  }
}

run "the_amplitude_pipeline_runs_as_its_loader" {
  command = plan

  assert {
    condition     = databricks_pipeline.amplitude.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["amplitude"].application_id
    error_message = "The Amplitude pipeline runs as sp_amplitude_loader, not as a person or the shared ingestor."
  }

  assert {
    condition     = databricks_pipeline.amplitude.catalog == "raw" && databricks_pipeline.amplitude.schema == "amplitude"
    error_message = "The Amplitude pipeline writes raw.amplitude."
  }

  assert {
    condition     = [for a in databricks_permissions.amplitude_job.access_control : a.permission_level if a.service_principal_name == data.databricks_service_principal.github_action.application_id] == ["IS_OWNER"]
    error_message = "github-action owns the Amplitude job, not a person."
  }

  assert {
    condition     = databricks_job.amplitude.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["amplitude"].application_id
    error_message = "The job that starts the pipeline runs as the loader, not as a person."
  }

  assert {
    condition     = databricks_grant.amplitude_connection.principal == databricks_service_principal.raw_source_loader["amplitude"].application_id && databricks_grant.amplitude_connection.privileges == toset(["USE_CONNECTION", "MANAGE"])
    error_message = "The pipeline's run-as identity needs USE_CONNECTION and MANAGE on the connection, and nothing more."
  }

  assert {
    condition     = contains(local.metastore_grants["amplitude_ingestor"].privileges, "CREATE_EXTERNAL_METADATA")
    error_message = "The Amplitude pipeline needs CREATE_EXTERNAL_METADATA to record source lineage."
  }
}


# The dbt build promotes the scored models, so the group that used to register them
# must not keep the rights to do it: an owner is what controls a model's versions.
run "the_dbt_build_promotes_and_ml_users_loses_model_rights" {
  command = plan

  assert {
    condition     = toset(databricks_grant.model_predictions_ml_users.privileges) == toset(["USE_SCHEMA"])
    error_message = "ml-users must not keep CREATE_MODEL or CREATE_MODEL_VERSION on model_predictions; an owner controls a model."
  }
}

run "the_ddhq_pipeline_runs_as_its_loader" {
  command = plan

  assert {
    condition     = databricks_pipeline.ddhq_gdrive.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["ddhq"].application_id
    error_message = "The DDHQ pipeline runs as sp_ddhq_loader, not as a person or the shared ingestor."
  }

  assert {
    condition     = databricks_pipeline.ddhq_gdrive.catalog == "raw" && databricks_pipeline.ddhq_gdrive.schema == "ddhq"
    error_message = "The DDHQ pipeline writes raw.ddhq."
  }

  assert {
    condition     = databricks_job.ddhq_gdrive.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["ddhq"].application_id
    error_message = "The job that starts the pipeline runs as the loader, not as a person."
  }

  assert {
    condition     = [for a in databricks_permissions.ddhq_gdrive_job.access_control : a.permission_level if a.service_principal_name == data.databricks_service_principal.github_action.application_id] == ["IS_OWNER"]
    error_message = "github-action owns the DDHQ job, not a person."
  }

  assert {
    condition     = databricks_grant.ddhq_gdrive_connection.principal == databricks_service_principal.raw_source_loader["ddhq"].application_id && databricks_grant.ddhq_gdrive_connection.privileges == toset(["USE_CONNECTION"])
    error_message = "The pipeline's run-as identity needs USE_CONNECTION on the connection, and nothing more."
  }
}

run "the_ddhq_sheet_is_fully_refreshed_as_its_loader" {
  command = plan

  assert {
    condition     = databricks_pipeline.ddhq_gsheet.run_as[0].service_principal_name == databricks_service_principal.raw_source_loader["ddhq"].application_id
    error_message = "The DDHQ Sheet pipeline runs as sp_ddhq_loader."
  }

  assert {
    condition     = databricks_job.ddhq_gsheet.task[0].pipeline_task[0].full_refresh == true
    error_message = "The Sheet is edited in place and structured ingestion reads a file once, so every run is a full refresh."
  }

  assert {
    condition     = databricks_job.ddhq_gdrive.task[0].pipeline_task[0].full_refresh == false
    error_message = "The CSV pipeline is incremental: each dated file is read once."

  }
}

run "the_ddhq_sheet_uses_the_only_schema_mode_excel_accepts" {
  command = plan

  assert {
    condition     = alltrue([for o in databricks_pipeline.ddhq_gsheet.ingestion_definition[0].objects : o.table[0].connector_options[0].gdrive_options[0].file_ingestion_options[0].schema_evolution_mode == "NONE"])
    error_message = "EXCEL ingestion rejects every schema evolution mode except NONE."
  }
}

run "the_ddhq_csvs_are_read_with_rfc_quote_escaping" {
  command = plan

  assert {
    condition     = alltrue([for o in databricks_pipeline.ddhq_gdrive.ingestion_definition[0].objects : o.table[0].connector_options[0].gdrive_options[0].file_ingestion_options[0].format_options["escape"] == "\""])
    error_message = "DDHQ doubles quotes inside fields; with the default backslash escape, rows with a quote in a name shift columns."
  }
}

run "airflow_reads_in_the_clear_as_pii_viewer" {
  command = plan

  # matcha, reverse-ETL and the election-api sync run as the airflow
  # principals and compare or ship real names, emails and phones. A mask on
  # their inputs would match and write on hashed and nulled values.
  assert {
    condition = alltrue([
      for k in ["airflow", "airflow_dev"] :
      databricks_group_member.airflow_in_pii_viewer[k].member_id == databricks_service_principal.airflow[k].id
    ])
    error_message = "Both airflow principals must be pii_viewer members, so no mask applies to them."
  }

  assert {
    condition = alltrue([
      for k in ["airflow", "airflow_dev"] :
      databricks_group_member.airflow_in_pii_viewer[k].group_id == databricks_group.role_pii_viewer.id
    ])
    error_message = "The airflow membership must be in pii_viewer, the group every masking policy excepts."
  }

  assert {
    condition     = contains(local.policy_except_principals, databricks_group.role_pii_viewer.display_name)
    error_message = "pii_viewer must stay excepted from the masks, or this membership exempts nothing."
  }
}

run "ddhq_pipelines_declare_the_table_configuration_databricks_stores" {
  command = plan

  # Databricks returns an empty table_configuration on every DDHQ table object;
  # left undeclared, every plan shows both pipelines updating to remove it.
  assert {
    condition = alltrue(flatten([
      for p in [databricks_pipeline.ddhq_gdrive, databricks_pipeline.ddhq_gsheet] : [
        for o in p.ingestion_definition[0].objects : length(o.table[0].table_configuration) == 1
      ]
    ]))
    error_message = "Each DDHQ table object must declare its (empty) table_configuration."
  }
}

run "raw_and_dev_mask_everyone_but_the_clear_readers" {
  command = plan

  assert {
    condition = alltrue([
      for k, p in databricks_policy_info.enforced_mask_columns : length(p.to_principals) == 1 && contains(p.to_principals, "account users")
    ])
    error_message = "The raw and dev masks apply to account users, so a principal outside the role chain is masked too."
  }

  assert {
    condition     = length(databricks_policy_info.enforced_mask_columns) == 4
    error_message = "raw and dev each carry both column masks."
  }

  assert {
    condition = alltrue([
      for k, p in databricks_policy_info.enforced_mask_columns :
      startswith(p.column_mask.function_name, "goodparty_data_catalog.governance.")
    ])
    error_message = "Every catalog's masks use the one set of prod governance functions, so a value hashes alike everywhere."
  }

  assert {
    condition = alltrue([
      for k, p in databricks_policy_info.enforced_mask_columns :
      !contains(p.except_principals, "analyst") && !contains(p.except_principals, "account users")
    ])
    error_message = "analyst is the masked reader; it must never be excepted."
  }

  assert {
    condition     = contains(databricks_policy_info.enforced_mask_columns["raw.mask_identifier"].except_principals, "ingestor")
    error_message = "Loaders merge on clear keys, so ingestor is exempt on raw."
  }

  assert {
    condition = alltrue(flatten([
      for k, p in databricks_policy_info.enforced_mask_columns : [
        for src, g in databricks_group.raw_source_ingestor : contains(p.except_principals, g.display_name)
      ] if startswith(k, "raw.")
    ]))
    error_message = "Every per-source ingestor is excepted on raw, or its loader merges on masked keys."
  }

  assert {
    condition     = !contains(databricks_policy_info.enforced_mask_columns["dev.mask_identifier"].except_principals, "ingestor")
    error_message = "The loader exemption is raw-only."
  }
}

run "no_raw_or_dev_row_filter_until_raw_tables_are_classified" {
  command = plan

  assert {
    condition     = length(databricks_policy_info.enforced_closed_until_classified) == 0
    error_message = "No raw table carries classified=true yet, so a raw or dev row filter would empty raw tables, prod views over them and dev models built from them."
  }
}

run "raw_and_dev_except_no_engineer_group" {
  command = plan

  # Engineers read raw and dev in the clear only by elevating to pii_viewer.
  assert {
    condition = alltrue(concat(
      [for k, p in databricks_policy_info.enforced_mask_columns : !contains(p.except_principals, "data-engineers")],
      [for k, p in databricks_policy_info.enforced_closed_until_classified : !contains(p.except_principals, "data-engineers")],
    ))
    error_message = "raw and dev must not except data-engineers; engineers elevate to pii_viewer."
  }

  assert {
    condition     = alltrue([for k, p in databricks_policy_info.enforced_mask_columns : contains(p.except_principals, "pii_viewer")])
    error_message = "pii_viewer stays excepted on raw and dev."
  }
}

run "the_pseudonym_salt_is_classified" {
  command = plan

  # Without it the row filter empties the salt for the querying user, and every
  # identifier mask, prod, raw and dev, nulls or errors.
  assert {
    condition     = databricks_entity_tag_assignment.pseudonym_salt_classified.entity_name == "goodparty_data_catalog.governance.pseudonym_salt" && databricks_entity_tag_assignment.pseudonym_salt_classified.tag_key == "classified" && databricks_entity_tag_assignment.pseudonym_salt_classified.tag_value == "true"
    error_message = "The pseudonym salt must carry classified=true, or the masks that call pseudonym break."
  }
}
