variable "resource_group_name" {
  description = "Numele Resource Group-ului existent, creat de sandbox"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "Adresa IP, în format CIDR, de la care este permis SSH"
  type        = string
}

variable "vm_size" {
  description = "Dimensiunea mașinii virtuale"
  type        = string
  default     = "Standard_B1s"
}

variable "ssh_public_key_path" {
  description = "Calea către cheia publică SSH"
  type        = string
  default     = "~/.ssh/azure_nginx_lab.pub"
}
