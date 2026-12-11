terraform {
  required_version = ">= 1.9.0, < 2.0.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"

    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "azurerm" {
  features {
    # Lab only: let "terraform destroy" stop protection and purge the backup data,
    # otherwise the vault cannot be deleted. Do not use this in production.
    recovery_service {
      vm_backup_stop_protection_and_retain_data_on_destroy = false
      purge_protected_items_from_vault_on_destroy          = true
    }
  }

  # Sandbox accounts usually cannot register Azure resource providers
  resource_provider_registrations = "none"
}

data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-nginx-lab"
  address_space       = ["10.0.0.0/16"]
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
}

resource "azurerm_subnet" "lab" {
  name                 = "snet-web"
  resource_group_name  = data.azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = ["10.0.1.0/24"]
}

resource "azurerm_public_ip" "lab" {
  count               = var.vm_count
  name                = "pip-nginx-${count.index + 1}"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_security_group" "lab" {
  name                = "nsg-web"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name

  security_rule {
    name                       = "allow-ssh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.allowed_ssh_cidr
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "allow-http"
    priority                   = 101
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "lab" {
  subnet_id                 = azurerm_subnet.lab.id
  network_security_group_id = azurerm_network_security_group.lab.id
}

resource "azurerm_network_interface" "lab" {
  count               = var.vm_count
  name                = "nic-nginx-${count.index + 1}"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.lab.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.lab[count.index].id
  }
}

resource "azurerm_linux_virtual_machine" "lab" {
  count                 = var.vm_count
  name                  = "vm-nginx-${count.index + 1}"
  location              = data.azurerm_resource_group.lab.location
  resource_group_name   = data.azurerm_resource_group.lab.name
  size                  = var.vm_size
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.lab[count.index].id]

  admin_ssh_key {
    username   = "azureuser"
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0644"
  content = templatefile("${path.module}/inventory.tftpl", {
    public_ips = azurerm_public_ip.lab[*].ip_address
  })
}

resource "azurerm_public_ip" "lb" {
  name                = "pip-lb"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_lb" "lab" {
  name                = "lb-nginx"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
  sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "frontend"
    public_ip_address_id = azurerm_public_ip.lb.id
  }
}

resource "azurerm_lb_backend_address_pool" "lab" {
  name            = "backend-pool"
  loadbalancer_id = azurerm_lb.lab.id
}

resource "azurerm_network_interface_backend_address_pool_association" "lab" {
  count                   = var.vm_count
  network_interface_id    = azurerm_network_interface.lab[count.index].id
  ip_configuration_name   = "internal"
  backend_address_pool_id = azurerm_lb_backend_address_pool.lab.id
}

resource "azurerm_lb_probe" "lab" {
  name            = "http-probe"
  loadbalancer_id = azurerm_lb.lab.id
  protocol        = "Http"
  port            = 80
  request_path    = "/"
}

resource "azurerm_lb_rule" "lab" {
  name                           = "http-rule"
  loadbalancer_id                = azurerm_lb.lab.id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "frontend"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.lab.id]
  probe_id                       = azurerm_lb_probe.lab.id
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_storage_account" "lab" {
  name                            = "stnginx${random_string.suffix.result}"
  resource_group_name             = data.azurerm_resource_group.lab.name
  location                        = data.azurerm_resource_group.lab.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
}

resource "azurerm_storage_container" "lab" {
  name                  = "web-content"
  storage_account_id    = azurerm_storage_account.lab.id
  container_access_type = "private"
}

resource "azurerm_log_analytics_workspace" "lab" {
  name                = "log-nginx-lab"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

resource "azurerm_monitor_diagnostic_setting" "lb" {
  name                       = "diag-lb"
  target_resource_id         = azurerm_lb.lab.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.lab.id

  enabled_metric {
    category = "AllMetrics"
  }
}


resource "azurerm_monitor_action_group" "lab" {
  name                = "ag-nginx-lab"
  resource_group_name = data.azurerm_resource_group.lab.name
  short_name          = "nginxlab"

  email_receiver {
    name          = "owner"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_metric_alert" "cpu" {
  count               = var.vm_count
  name                = "alert-cpu-vm-${count.index + 1}"
  resource_group_name = data.azurerm_resource_group.lab.name
  scopes              = [azurerm_linux_virtual_machine.lab[count.index].id]
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.lab.id
  }
}

resource "azurerm_recovery_services_vault" "lab" {
  name                = "rsv-nginx-lab"
  location            = data.azurerm_resource_group.lab.location
  resource_group_name = data.azurerm_resource_group.lab.name
  sku                 = "Standard"
}

resource "azurerm_backup_policy_vm" "daily" {
  name                = "policy-daily"
  resource_group_name = data.azurerm_resource_group.lab.name
  recovery_vault_name = azurerm_recovery_services_vault.lab.name

  backup {
    frequency = "Daily"
    time      = "10:30"
  }

  retention_daily {
    count = 7
  }
}

resource "azurerm_backup_protected_vm" "lab" {
  count               = var.vm_count
  resource_group_name = data.azurerm_resource_group.lab.name
  recovery_vault_name = azurerm_recovery_services_vault.lab.name
  source_vm_id        = azurerm_linux_virtual_machine.lab[count.index].id
  backup_policy_id    = azurerm_backup_policy_vm.daily.id
}

