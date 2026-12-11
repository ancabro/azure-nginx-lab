output "resource_group_location" {
  description = "location of the resource group"
  value       = data.azurerm_resource_group.lab.location
}

output "public_ip_addresses" {
  description = "Public IP addresses of the web VMs"
  value       = azurerm_public_ip.lab[*].ip_address
}

output "lb_public_ip" {
  description = "LB public IP address"
  value       = azurerm_public_ip.lb.ip_address
}

output "st_account_name" {
  description = "storage account name"
  value       = azurerm_storage_account.lab.name
}

output "primary_blob_endpoint" {
  description = "blob address"
  value       = azurerm_storage_account.lab.primary_blob_endpoint
}
