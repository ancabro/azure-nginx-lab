variable "resource_group_name" {
  description = "Numele Resource Group-ului existent, creat de sandbox"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "Adresa IP, în format CIDR, de la care este permis SSH"
  type        = string
}
