# Azure Nginx Lab

A small portfolio project: **Terraform** creates the infrastructure in Azure, **Ansible** installs and configures **Nginx** on Linux VMs behind an Azure **Load Balancer**, and **Git** tracks every change. The project also creates a private **Blob Storage** container.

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

Storage Account (Standard, LRS, TLS 1.2, no public blobs)
 └── Blob container "web-content" (private)

Monitoring
 ├── Log Analytics workspace  <── load balancer metrics (diagnostic setting)
 └── Action group (e-mail)    <── one CPU alert per VM (average > 80%)

Backup
 └── Recovery Services vault ── daily policy (10:30 UTC, 7 days kept) ── both VMs
```

The NSG is associated with the subnet. The number of VMs is set by the `vm_count` variable (default 2), using Terraform `count`. The storage account name must be unique worldwide, so Terraform adds a random 6-character suffix (`stnginx<suffix>`).

## Repository layout

```text
terraform/   infrastructure (network, firewall, public IPs, VMs, load balancer, storage)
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
| `alert_email` | e-mail address that receives alerts (marked `sensitive`) | none |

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
alert_email         = "<YOUR_EMAIL>"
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

The outputs are `public_ip_addresses` (the VMs), `lb_public_ip` (the load balancer), `st_account_name` and `primary_blob_endpoint` (the storage account).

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

### 7. Verify the storage account

The container is private. Upload a test file, then compare anonymous access with a SAS link. Replace `<STORAGE_ACCOUNT>` with the `st_account_name` output.

```bash
echo "Hello from Blob Storage" > ~/hello.txt
az storage blob upload --account-name <STORAGE_ACCOUNT> --container-name web-content --name hello.txt --file ~/hello.txt --auth-mode key
```

Anonymous access must be refused (`409`, `PublicAccessNotPermitted`):

```bash
curl -i https://<STORAGE_ACCOUNT>.blob.core.windows.net/web-content/hello.txt
```

A SAS link gives temporary, read-only access to that one file, without sharing the account key:

```bash
az storage blob generate-sas --account-name <STORAGE_ACCOUNT> --container-name web-content --name hello.txt --permissions r --expiry "$(date -u -d '+1 hour' '+%Y-%m-%dT%H:%MZ')" --https-only --full-uri --auth-mode key -o tsv
```

Treat the SAS URL as a secret until it expires: do not commit or share it. Delete the test file when you are done.

### 8. Verify monitoring

The load balancer sends its metrics to the Log Analytics workspace, and every VM has a CPU alert that notifies the action group.

```bash
az monitor diagnostic-settings list --resource <LB_RESOURCE_ID> -o table
az monitor metrics alert list --resource-group <RESOURCE_GROUP_NAME> -o table
az monitor action-group list --resource-group <RESOURCE_GROUP_NAME> -o table
```

Metrics take a few minutes to appear in the workspace. Each alert evaluates the average CPU of one VM every 5 minutes over a 15-minute window.

### 9. Verify backup

Every VM is protected by the daily policy in the Recovery Services vault. The first backup is a full copy and takes 15 to 30 minutes on a small VM; later ones are incremental.

```bash
az backup item list --resource-group <RESOURCE_GROUP_NAME> --vault-name rsv-nginx-lab -o table
az backup recoverypoint list --resource-group <RESOURCE_GROUP_NAME> --vault-name rsv-nginx-lab --container-name <CONTAINER_NAME> --item-name <ITEM_NAME> -o table
```

The backup time must be a full hour or a half hour (`HH:00` or `HH:30`) and is in UTC. A backup can also be started on demand from the portal (Backup items, then Backup now).

To test a restore, restore the disks of one VM into a new disk (the running VM is not touched):

```bash
az backup restore restore-disks --resource-group <RESOURCE_GROUP_NAME> --vault-name rsv-nginx-lab \
  --container-name vm-nginx-1 --item-name vm-nginx-1 --rp-name <RECOVERY_POINT_NAME> \
  --storage-account <STORAGE_ACCOUNT_NAME> --target-resource-group <RESOURCE_GROUP_NAME>
```

The restore creates an unattached disk and a temporary container in the storage account. Neither is managed by Terraform, so delete both afterwards (`az disk delete` and `az storage container delete`).

### 10. Clean up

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
- The alert e-mail address is a `sensitive` variable kept in `terraform.tfvars`, so it is never committed.
- The storage account refuses anonymous access to blobs (`allow_nested_items_to_be_public = false`), requires TLS 1.2 or newer, and the container is private.

**Known limitations:**

- The site uses plain HTTP, without TLS.
- Every VM also has its own public IP, only to keep SSH and Ansible simple. A production setup would remove them and use Azure Bastion or load balancer NAT rules.
- A VPN exit IP is usually shared with other users, so a `/32` rule for it is less restrictive than it looks.
- State is stored locally, so it is not suitable for teamwork. A remote backend with locking (for example Azure Storage) would be needed.
- Monitoring is basic: only load balancer metrics are collected, and there is a single alert type (CPU). There are no VM logs and no memory or disk alerts.
- Backup keeps only 7 daily restore points. A restore of the OS disk of one VM was tested (the new disk appeared, and it was deleted afterwards), but a restored VM was never booted. A vault that holds restore points cannot be removed by a plain `terraform destroy`: stop the protection and delete the backup data first (soft delete keeps deleted data for 14 days).
- The storage account uses LRS replication (copies in one datacenter only) and is reachable from the Internet over HTTPS. Access in this lab uses the account key and SAS links; a production setup would use Microsoft Entra ID with RBAC roles and restrict the network with a firewall or private endpoint.

## Troubleshooting: SSH connection timed out

**Symptom:** `ssh` ended with `Connection timed out`, although the VM was running and the NSG rule was in place.

**Checks:**

- `az vm run-command` showed that port 22 was listening on the VM.
- I was using NordVPN, and the public IP allowed in the NSG did not work for the SSH connection.

**Fix:** I reconnected the VPN, updated `allowed_ssh_cidr` and applied the change.

**Lesson:** a timeout usually points to the network or the firewall, not to the SSH key. Check your current public IP first.
