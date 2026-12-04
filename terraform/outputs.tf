output "resource_group_location" {
  description = "location of the resource group"
  value       = data.azurerm_resource_group.lab.location
}
