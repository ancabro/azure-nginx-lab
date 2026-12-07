# Azure Nginx Lab

A small portfolio project: **Terraform** creates the infrastructure in Azure, **Ansible** installs and configures **Nginx** on a Linux VM, and **Git** tracks every change.

## Architecture

```text
Internet
   |
Public IP
   |
NSG  (22/tcp: one allowed IP | 80/tcp: Internet)
   |
Virtual Network 10.0.0.0/16
 └── Subnet 10.0.1.0/24
       └── NIC ── VM (Ubuntu 24.04, Nginx)
```

The NSG is associated with the subnet.

## Repository layout

```text
terraform/   infrastructure (network, firewall, public IP, VM)
ansible/     server configuration (Nginx and the web page)
```

## Prerequisites

| Tool | Version used |
|---|---|
| Git | 2.43.0 |
| Terraform | 1.17.3 |
| Azure CLI | 2.94.0 |
| Ansible (core) | 2.16.3 |

You also need an Azure subscription with an **existing Resource Group**. This project was built in a Pluralsight sandbox, where the group is created in advance, so Terraform reads it with a `data` source instead of creating it.

## How to run

### 1. Sign in to Azure

```bash
az login
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
```

### 2. Create an SSH key

Skip this if the key already exists.

```bash
ssh-keygen -t rsa -b 4096 -f ~/.ssh/azure_nginx_lab
ssh-add ~/.ssh/azure_nginx_lab
```

### 3. Set your variables

Create `terraform/terraform.tfvars` (ignored by Git):

```hcl
resource_group_name = "<RESOURCE_GROUP_NAME>"
allowed_ssh_cidr    = "<YOUR_PUBLIC_IP>/32"
```

### 4. Create the infrastructure

```bash
cd terraform
terraform init
terraform fmt
terraform validate
terraform plan -out=lab.tfplan
terraform apply lab.tfplan
```

Note the `public_ip_address` output.

### 5. Configure the server

```bash
cd ../ansible
cp inventory.ini.example inventory.ini
```

In `inventory.ini`, replace `IP_PUBLIC_VM` with the public IP. Connect once over SSH to accept the host key, then type `exit`:

```bash
ssh -i ~/.ssh/azure_nginx_lab azureuser@<PUBLIC_IP>
```

Test the connection and run the playbook:

```bash
ansible web -m ping
ansible-playbook nginx.yml
```

### 6. Verify

```bash
curl http://<PUBLIC_IP>
```

You should see the custom page.

### 7. Clean up

```bash
cd ../terraform
terraform destroy
```

This removes the resources managed by Terraform. The Resource Group stays, because it is only read.

## Security decisions

- SSH is allowed from a single public IP (`/32`), not from the whole Internet.
- The VM uses SSH key authentication.
- State files, saved plans, `terraform.tfvars` and the real inventory are not committed.
- HTTP (port 80) is open to the Internet on purpose, because this is a web server.

**Known limitations:** the site uses plain HTTP, without TLS. A VPN exit IP is usually shared with other users, so a `/32` rule for it is less restrictive than it looks.

## Troubleshooting: SSH connection timed out

**Symptom:** `ssh` ended with `Connection timed out`, although the VM was running and the NSG rule was in place.

**Checks:**

- `az vm run-command` showed that port 22 was listening on the VM.
- I was using NordVPN, and the public IP allowed in the NSG did not work for the SSH connection.

**Fix:** I reconnected the VPN, updated `allowed_ssh_cidr` and applied the change.

**Lesson:** a timeout usually points to the network or the firewall, not to the SSH key. Check your current public IP first.
