terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.117"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

# Who is running Terraform? (you)
data "azurerm_client_config" "current" {}

# 1. Resource group: the folder that holds everything
resource "azurerm_resource_group" "main" {
  name     = "rg-inventory-${var.yourname}"
  location = var.location
  tags     = var.tags
}

# ---------- THE SAFE: Key Vault ----------

# 2. Key Vault: stores the database connection string
resource "azurerm_key_vault" "main" {
  name                       = "kv-inventory-${var.yourname}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  enable_rbac_authorization  = true
  soft_delete_retention_days = 7
  tags                       = var.tags
}

# 3. Lets you write secrets to the vault
resource "azurerm_role_assignment" "kv_admin_self" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# 4. A new permission takes time to start working, so wait before using it
resource "time_sleep" "wait_for_role" {
  depends_on      = [azurerm_role_assignment.kv_admin_self]
  create_duration = "90s"
}

# ---------- THE STOCKROOM LEDGER: SQL ----------

# 5. Generates the database password, so nobody types it into a file
resource "random_password" "sql" {
  length           = 24
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "-_!"
}

# 6. SQL server: the host for the database
resource "azurerm_mssql_server" "main" {
  name                         = "sql-inventory-${var.yourname}"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = var.sql_location
  version                      = "12.0"
  administrator_login          = "sqladmin"
  administrator_login_password = random_password.sql.result
  minimum_tls_version          = "1.2"
  tags                         = var.tags
}

# 7. Lets Azure services reach the server. This is broad: a private endpoint is the production answer
resource "azurerm_mssql_firewall_rule" "allow_azure_services" {
  name             = "AllowAzureServices"
  server_id        = azurerm_mssql_server.main.id
  start_ip_address = "0.0.0.0"
  end_ip_address   = "0.0.0.0"
}

# 8. The database itself
resource "azurerm_mssql_database" "inventory" {
  name                 = "InventoryDB"
  server_id            = azurerm_mssql_server.main.id
  sku_name             = "Basic"
  storage_account_type = "Local"
  tags                 = var.tags
}

# 9. The connection string, written the way Python's SQL driver expects it
resource "azurerm_key_vault_secret" "db_connection" {
  name         = "SqlConnectionString"
  key_vault_id = azurerm_key_vault.main.id
  value = join(";", [
    "Driver={ODBC Driver 18 for SQL Server}",
    "Server=tcp:${azurerm_mssql_server.main.fully_qualified_domain_name},1433",
    "Database=${azurerm_mssql_database.inventory.name}",
    "Uid=${azurerm_mssql_server.main.administrator_login}",
    "Pwd=${random_password.sql.result}",
    "Encrypt=yes",
    "TrustServerCertificate=no",
    "Connection Timeout=30",
  ])
  depends_on = [time_sleep.wait_for_role]
}

# ---------- THE WAITING LINE: Service Bus ----------

# 10. Namespace: the container for queues. Basic supports queues and has no hourly charge
resource "azurerm_servicebus_namespace" "main" {
  name                = "sbns-inventory-${var.yourname}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "Basic"
  tags                = var.tags
}

# 11. Queue: where each sale waits its turn
resource "azurerm_servicebus_queue" "sale_events" {
  name                  = "sale-events"
  namespace_id          = azurerm_servicebus_namespace.main.id
  max_size_in_megabytes = 1024
  lock_duration         = "PT1M" # the Function gets 1 minute per message
  max_delivery_count    = 3      # after 3 failures, move it to the dead-letter queue
}

# 12. Lets you send and view test sales in the portal
resource "azurerm_role_assignment" "sb_owner_self" {
  scope                = azurerm_servicebus_namespace.main.id
  role_definition_name = "Azure Service Bus Data Owner"
  principal_id         = data.azurerm_client_config.current.object_id
}

# ---------- THE ADVISOR: Azure OpenAI ----------

# 13. AI account with keys switched off: callers must sign in with an identity
resource "azurerm_cognitive_account" "openai" {
  name                  = "oai-inventory-${var.yourname}"
  location              = var.ai_location
  resource_group_name   = azurerm_resource_group.main.name
  kind                  = "OpenAI"
  sku_name              = "S0"
  custom_subdomain_name = "oai-inventory-${var.yourname}"
  local_auth_enabled    = false
  tags                  = var.tags
}

# 14. The model. "restock-advisor" is the name the Logic App calls
resource "azurerm_cognitive_deployment" "restock" {
  name                 = "restock-advisor"
  cognitive_account_id = azurerm_cognitive_account.openai.id
  model {
    format  = "OpenAI"
    name    = var.ai_model.name
    version = var.ai_model.version
  }
  scale {
    type     = "GlobalStandard"
    capacity = 10
  }
}

# ---------- THE LOGBOOK: monitoring ----------

# 15. Log Analytics workspace: where logs are stored
resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-inventory-${var.yourname}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

# 16. Application Insights: collects the Function's logs and sends them to 15
resource "azurerm_application_insights" "main" {
  name                = "appi-inventory-${var.yourname}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "web"
  tags                = var.tags
}

# ---------- THE STOCK CLERK: the Function ----------

# 17. Storage the Function needs to run
resource "azurerm_storage_account" "functions" {
  name                     = "stfninventory${var.yourname}"
  resource_group_name      = azurerm_resource_group.main.name
  location                 = azurerm_resource_group.main.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  min_tls_version          = "TLS1_2"
  tags                     = var.tags
}

# 18. Y1 is the pay-per-run plan
resource "azurerm_service_plan" "functions" {
  name                = "asp-fn-inventory-${var.yourname}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "Y1"
  tags                = var.tags
}

# 19. Function App: the home for the Python code (empty until Step 5)
resource "azurerm_linux_function_app" "sale_processor" {
  name                       = "func-inventory-${var.yourname}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  service_plan_id            = azurerm_service_plan.functions.id
  storage_account_name       = azurerm_storage_account.functions.name
  storage_account_access_key = azurerm_storage_account.functions.primary_access_key
  https_only                 = true

  identity {
    type = "SystemAssigned"
  }

  site_config {
    application_insights_connection_string = azurerm_application_insights.main.connection_string
    application_stack {
      python_version = "3.12"
    }
  }

  app_settings = {
    # Not the password itself: a pointer to it in Key Vault
    "SqlConnectionString" = "@Microsoft.KeyVault(SecretUri=${azurerm_key_vault_secret.db_connection.versionless_id})"
    # No key here either: the Function signs in to Service Bus with its identity
    "ServiceBusConnection__fullyQualifiedNamespace" = "${azurerm_servicebus_namespace.main.name}.servicebus.windows.net"
    # Tells Azure to install the Python libraries for us
    "SCM_DO_BUILD_DURING_DEPLOYMENT" = "true"
    "ENABLE_ORYX_BUILD"              = "true"
  }

  tags = var.tags
}

# 20. The Function may read secrets, and nothing else in the vault
resource "azurerm_role_assignment" "func_kv_reader" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_function_app.sale_processor.identity[0].principal_id
}

# 21. The Function may receive from this one queue, but not send
resource "azurerm_role_assignment" "func_sb_receiver" {
  scope                = azurerm_servicebus_queue.sale_events.id
  role_definition_name = "Azure Service Bus Data Receiver"
  principal_id         = azurerm_linux_function_app.sale_processor.identity[0].principal_id
}

# ---------- THE MORNING EMAIL: Logic App ----------

# 22. An empty workflow. You add its steps in the designer
resource "azurerm_logic_app_workflow" "daily" {
  name                = "la-restock-daily-${var.yourname}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  identity {
    type = "SystemAssigned"
  }
  tags = var.tags

  # The steps you add in the designer belong to you, so Terraform leaves them alone
  lifecycle {
    ignore_changes = [parameters, workflow_parameters]
  }
}

# 23. The Logic App may use the AI model, without a key
resource "azurerm_role_assignment" "logic_openai_user" {
  scope                = azurerm_cognitive_account.openai.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = azurerm_logic_app_workflow.daily.identity[0].principal_id
}
