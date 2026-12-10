variable "resource_group_name" {
  description = "existing Resource Group-ului name"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "IP address, CIDR format"
  type        = string
  validation {
    condition     = can(cidrhost(var.allowed_ssh_cidr, 0)) && can(regex("^[0-9.]+/32$", var.allowed_ssh_cidr))
    error_message = "It must to be a single IP address in CIDR format, for example 203.5.115.2/32"
  }
}

variable "vm_size" {
  description = "VM size"
  type        = string
  default     = "Standard_B1s"
}

variable "ssh_public_key_path" {
  description = "SSH public key path"
  type        = string
  default     = "~/.ssh/azure_nginx_lab.pub"
}

variable "vm_count" {
  description = "Number of web VMs"
  type        = number
  default     = 2
}

variable "alert_email" {
  description = "E-mail address that receives alerts"
  type        = string
  sensitive   = true
}
