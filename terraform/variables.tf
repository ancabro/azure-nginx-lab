variable "resource_group_name" {
  description = "Name of the existing Resource Group"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "Single IP address allowed to connect over SSH, in CIDR format (/32)"
  type        = string
  validation {
    condition     = can(cidrhost(var.allowed_ssh_cidr, 0)) && can(regex("^[0-9.]+/32$", var.allowed_ssh_cidr))
    error_message = "It must be a single IP address in CIDR format, for example 203.0.113.5/32."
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

  validation {
    condition     = var.vm_count >= 1 && var.vm_count <= 5
    error_message = "vm_count must be between 1 and 5."
  }
}

variable "alert_email" {
  description = "E-mail address that receives alerts"
  type        = string
  sensitive   = true
}
