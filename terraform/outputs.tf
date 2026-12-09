output "resource_group_location" {
  description = "location of the resource group"
  value       = data.azurerm_resource_group.lab.location
}

output "public_ip_addresses" {
  description = "public IP address"
  value       = azurerm_public_ip.lab[*].ip_address
}

output "lb_public_ip" {
  description = "LB public IP address"
  value       = azurerm_public_ip.lb.ip_address
}
