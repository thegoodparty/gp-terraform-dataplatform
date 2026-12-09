output "catalog_name" {
  description = "Name of the main data catalog"
  value       = databricks_catalog.main.name
}

output "loaded_marts" {
  description = "Marts loaded from YAML configuration"
  value       = [for mart in local.marts : mart.name]
}

output "mart_schemas" {
  description = "All mart schema full names"
  value = {
    for name, schema in databricks_schema.marts :
    name => "${databricks_catalog.main.name}.${schema.name}"
  }
}

output "mart_reader_groups" {
  description = "Display names of mart reader account-level groups"
  value = {
    for name, group in databricks_group.mart_readers_account :
    name => group.display_name
  }
}

output "dbt_developers_group" {
  description = "Display name of dbt-developers account-level group"
  value       = databricks_group.dbt_developers_account.display_name
}

# =============================================================================
# L2 Voter-File Staging Outputs
# =============================================================================

output "l2_voter_files_role_arns" {
  description = "Set as role_arn in each environment's aws_default Airflow connection extra."
  value       = { for env, role in aws_iam_role.l2_voter_files : env => role.arn }
}

# =============================================================================
# Product Agent Outputs
# =============================================================================

output "agent_service_principals" {
  description = "Application IDs of the product agent service principals"
  value = {
    for key, sp in databricks_service_principal.agent :
    key => sp.application_id
  }
}

output "agent_warehouses" {
  description = "Names and IDs of the product agent SQL warehouses"
  value = {
    for key, wh in databricks_sql_endpoint.agent :
    key => {
      name = wh.name
      id   = wh.id
    }
  }
}

# =============================================================================
# Analytics Governance Loop Outputs
# =============================================================================

output "product_analytics_service_principal" {
  description = "Application (client) ID of the product_analytics service principal — the OAuth M2M client_id for the analytics governance loop"
  value       = databricks_service_principal.product_analytics.application_id
}

# =============================================================================
# Astronomer (Astro) Outputs
# =============================================================================

output "astro_workspace_id" {
  description = "Astro workspace ID"
  value       = astro_workspace.data_engineering.id
}

output "astro_workspace_name" {
  description = "Astro workspace name"
  value       = astro_workspace.data_engineering.name
}

output "astro_deployments" {
  description = "Astro deployment details"
  value = {
    for name, deployment in astro_deployment.environments :
    name => {
      id            = deployment.id
      name          = deployment.name
      webserver_url = deployment.webserver_url
      workspace_id  = deployment.workspace_id
    }
  }
}

# =============================================================================
# gp-api Application Outputs
# =============================================================================

output "gp_api_service_principal" {
  description = "Application (client) ID of the gp-api service principal; the OAuth M2M client_id for the app's Databricks connection"
  value       = databricks_service_principal.gp_api.application_id
}

output "delegate_service_principal" {
  description = "Application (client) ID of the delegate service principal; the OAuth M2M client_id for Swarm and the PR reviewer"
  value       = databricks_service_principal.delegate.application_id
}

output "gp_api_warehouse" {
  description = "Name and ID of the gp-api SQL warehouse; the ID is the app's JDBC/HTTP path"
  value = {
    name = databricks_sql_endpoint.gp_api.name
    id   = databricks_sql_endpoint.gp_api.id
  }
}

output "gold_match_bedrock_role_arns" {
  description = "Per-environment role the gold-match pod assumes for Bedrock (the gold_match_aws_role_arn Airflow Variable on that deployment)."
  value       = { for env, role in aws_iam_role.gold_match_bedrock : env => role.arn }
}

# =============================================================================
# Governance Outputs
# =============================================================================

output "governed_tag_policy_ids" {
  description = "Tag policy id per governed tag key. The ASSIGN rule set hangs off these, so this is the handle for auditing who may write a tag."
  value       = { for key, policy in databricks_tag_policy.governed : key => policy.id }
}

output "governance_schema" {
  description = "Fully qualified schema holding the masking functions and the pseudonym salt."
  value       = databricks_schema.governance.id
}

output "analyst_policy_names" {
  description = "Names of the catalog policies applied to analyst. These are what SHOW EFFECTIVE POLICIES and DESCRIBE POLICY report."
  value = concat(
    [for key, policy in databricks_policy_info.mask_columns : policy.name],
    [databricks_policy_info.closed_until_classified.name],
  )
}

# =============================================================================
# Bifrost usage export (bifrost_usage_storage.tf)
# =============================================================================

output "bifrost_usage_reader_role_arn" {
  description = "IAM role Unity Catalog assumes to read the Bifrost usage export. The bucket policy in thegoodparty/ops admits exactly this ARN."
  value       = aws_iam_role.bifrost_usage.arn
}

output "bifrost_usage_external_location_url" {
  description = "The export prefix as Unity Catalog sees it; pairs with the loader's bifrost_export_bucket and bifrost_export_prefix Airflow Variables."
  value       = databricks_external_location.bifrost_usage.url
}

output "sheriff_databricks_application_id" {
  description = "Application id of the sheriff-databricks SP, for its manager grants and the sheriff secret."
  value       = databricks_service_principal.sheriff.application_id
}

output "vpc_ecs_jobs" {
  description = "Per Astro environment, the values its vpc_ecs_config Variable and aws_vpc_ecs connection need (subnets and security group come from omni)"
  value = {
    for env in keys(local.astro_workload_identities) : env => {
      launcher_role_arn      = aws_iam_role.airflow_ecs_launcher[env].arn
      task_definition_family = aws_ecs_task_definition.data_platform_jobs[env].family
      log_group              = aws_cloudwatch_log_group.data_platform_jobs[env].name
      image_repository       = aws_ecr_repository.data_platform_jobs.repository_url
      execution_role_arn     = aws_iam_role.data_platform_jobs_execution[env].arn
      cluster                = "${local.data_platform_jobs}-${env}"
    }
  }
}
