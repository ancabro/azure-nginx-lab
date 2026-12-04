terraform {
  required_version = ">= 1.9.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}

  # Conturile de sandbox nu au de obicei dreptul de a înregistra provideri Azure
  resource_provider_registrations = "none"
}

data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}
