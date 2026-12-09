# Azure Nginx Lab

A small portfolio project: **Terraform** creates the infrastructure in Azure, **Ansible** installs and configures **Nginx** on Linux VMs behind an Azure **Load Balancer**, and **Git** tracks every change.

## Architecture

```text
Internet
   |
Load Balancer public IP (80/tcp)
   |
Azure Load Balancer  (health probe: HTTP on port 80)
   |
Backend pool
   ├── VM 1 (Ubuntu 24.04, Nginx) ── own public IP, used for SSH and Ansible
   └── VM 2 (Ubuntu 24.04, Nginx) ── own public IP, used for SSH and Ansible

All VMs sit in one subnet, protected by an NSG
(22/tcp: one allowed IP | 80/tcp: Internet)

Virtual Network 10.0.0.0/16
 └── Subnet 10.0.1.0/24
```

The NSG is associated with the subnet. The number of VMs is set by the `vm_count` variable (default 2), using Terraform `count`.

## Repository layout

```text
terraform/   infrastructure (network, firewall, public IPs, VMs, load balancer)
ansible/     server configuration (Nginx and the web page, from a template)
.github/     CI workflow (format, validate and syntax checks)
```

## Prerequisites

| Tool | Version used |
|---|---|
| Git | 2.43.0 |
| Terraform | 1.17.3 |
| Azure CLI | 2.94.0 |
| Ansible (core) | 2.16.3 |

You also need an Azure subscription with an **existing Resource Group**. This project was built in a Pluralsight sandbox, where the group is created in advance, so Terraform reads it with a `data` source instead of creating it.

## Variables

| Variable | Purpose | Default |
|---|---|---|
| `resource_group_name` | existing Resource Group | none |
| `allowed_ssh_cidr` | the single IPv4 address allowed to use SSH, as `x.x.x.x/32` (validated) | none |
| `vm_count` | number of web VMs | `2` |
| `vm_size` | VM size | `Standard_B1s` |
| `ssh_public_key_path` | public key installed on the VMs | `~/.ssh/azure_nginx_lab.pub` |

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

If you use a VPN, keep it in the same state (on or off) for the whole session: the IP that Azure sees must match this value.

### 4. Create the infrastructure

```bash
cd terraform
terraform init
terraform fmt
terraform validate
terraform plan -out=lab.tfplan
terraform apply lab.tfplan
```

Read the plan before applying it: check how many resources are added, changed and destroyed.

The outputs are `public_ip_addresses` (the VMs) and `lb_public_ip` (the load balancer).

### 5. Configure the servers

`terraform apply` generates `ansible/inventory.ini` automatically from `terraform/inventory.tftpl`, with one line per VM.

```bash
cd ../ansible
cat inventory.ini
```

Connect once over SSH to **each** VM to accept its host key, then type `exit`:

```bash
ssh -i ~/.ssh/azure_nginx_lab azureuser@<VM_PUBLIC_IP>
```

Test the connection and run the playbook. The same playbook configures every VM in the `web` group:

```bash
ansible web -m ping
ansible-playbook nginx.yml
```

Run the playbook a second time: it should report `changed=0` for every server, because Ansible modules are idempotent.

### 6. Verify

The health probe needs a few seconds to mark the VMs as healthy. Then send several requests to the load balancer:

```bash
for i in $(seq 1 40); do curl -s http://<LB_PUBLIC_IP> | grep -o 'vm-nginx-[0-9]'; done | sort | uniq -c
```

You should see both `vm-nginx-1` and `vm-nginx-2`. The balancer chooses a VM by hashing the connection (addresses and ports), so the split is not an exact 50/50.

### 7. Clean up

```bash
cd ../terraform
terraform destroy
```

This removes the resources managed by Terraform. The Resource Group stays, because it is only read. Read the list before confirming.

## Continuous integration

A GitHub Actions workflow runs on every push and pull request:

- `terraform fmt -check`, `terraform init -backend=false` and `terraform validate`;
- `ansible-playbook --syntax-check`.

It does not run `plan` or `apply` and does not connect to Azure, so it needs no secrets. It checks syntax and formatting; it cannot tell whether a resource points to the right target.

## Security decisions

- SSH is allowed from a single public IP (`/32`), not from the whole Internet. A variable validation rejects anything that is not a single IPv4 address.
- The VMs use SSH key authentication.
- State files, saved plans, `terraform.tfvars` and the real inventory are not committed.
- HTTP (port 80) is open to the Internet on purpose, because this is a web server.
- Host key checking stays enabled in Ansible.

**Known limitations:**

- The site uses plain HTTP, without TLS.
- Every VM also has its own public IP, only to keep SSH and Ansible simple. A production setup would remove them and use Azure Bastion or load balancer NAT rules.
- A VPN exit IP is usually shared with other users, so a `/32` rule for it is less restrictive than it looks.
- State is stored locally, so it is not suitable for teamwork. A remote backend with locking (for example Azure Storage) would be needed.

## Troubleshooting: SSH connection timed out

**Symptom:** `ssh` ended with `Connection timed out`, although the VM was running and the NSG rule was in place.

**Checks:**

- `az vm run-command` showed that port 22 was listening on the VM.
- I was using NordVPN, and the public IP allowed in the NSG did not work for the SSH connection.

**Fix:** I reconnected the VPN, updated `allowed_ssh_cidr` and applied the change.

**Lesson:** a timeout usually points to the network or the firewall, not to the SSH key. Check your current public IP first.
