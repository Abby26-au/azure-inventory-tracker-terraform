output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "function_app_name" {
  value = azurerm_linux_function_app.sale_processor.name
}

output "servicebus_namespace" {
  value = azurerm_servicebus_namespace.main.name
}

output "logic_app_name" {
  value = azurerm_logic_app_workflow.daily.name
}

output "sql_server" {
  value = azurerm_mssql_server.main.fully_qualified_domain_name
}

output "sql_login" {
  value = azurerm_mssql_server.main.administrator_login
}

output "sql_password" {
  value     = random_password.sql.result
  sensitive = true
}

output "ai_url" {
  value = "https://${azurerm_cognitive_account.openai.custom_subdomain_name}.openai.azure.com/openai/v1/chat/completions"
}
