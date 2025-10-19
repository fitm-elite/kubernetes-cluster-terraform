# Kubernetes Cluster Terraform

Automated K3s Kubernetes cluster deployment using Terraform with remote SSH provisioning.

## Configuration

Copy the example configuration file:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` to define your cluster nodes:

- **Master nodes** (`role = "master"`): Control plane nodes. At least one required. Multiple masters enable HA.
- **Agent nodes** (`role = "agent"`): Worker nodes. Optional. Add as many as needed.

Example configuration:

```hcl
servers = {
  "k8s-master-1" = {
    role                 = "master"
    ssh_server           = "192.168.1.10"
    ssh_port             = 22
    ssh_username         = "root"
    ssh_password         = ""
    ssh_private_key_path = "~/.ssh/id_ed25519"
  }

  "k8s-agent-1" = {
    role                 = "agent"
    ssh_server           = "192.168.1.20"
    ssh_port             = 22
    ssh_username         = "root"
    ssh_password         = ""
    ssh_private_key_path = "~/.ssh/id_ed25519"
  }
}
```

## Terraform Commands

```bash
# Initialize Terraform
terraform init

# Preview changes
terraform plan

# Deploy the cluster
terraform apply

# Destroy the cluster
terraform destroy
```
