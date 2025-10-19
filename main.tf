terraform {
  required_providers {
    null = {
      source  = "hashicorp/null"
      version = ">= 3.1"
    }
  }

  required_version = ">= 1.3.0"
}

locals {
  master_nodes = {
    for key, value in var.servers : key => value
    if value.role == "master"
  }

  agent_nodes = {
    for key, value in var.servers : key => value
    if value.role == "agent"
  }

  first_master_key = keys(local.master_nodes)[0]
  first_master     = local.master_nodes[local.first_master_key]
}

resource "null_resource" "preflight" {
  triggers = {
    always_run = timestamp()
  }

  for_each = var.servers

  connection {
    type        = "ssh"
    host        = each.value.ssh_server
    port        = each.value.ssh_port
    user        = each.value.ssh_username
    private_key = file(each.value.ssh_private_key_path)
    password    = each.value.ssh_password
    timeout     = "2m"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo apt-get update && sudo apt-get upgrade -y",
      "sudo apt-get install -y git curl apt-transport-https ca-certificates software-properties-common",

      "sudo ufw disable",
    ]
  }

  provisioner "remote-exec" {
    inline = [
      "if [ -z \"$(git config --global --get user.name)\" ]; then",
      "    echo 'Setting Git user name...'",
      "    git config --global user.name '${var.github.username}'",
      "else",
      "    echo 'Git user name already configured: '$(git config --global --get user.name)",
      "fi",

      "if [ -z \"$(git config --global --get user.email)\" ]; then",
      "    echo 'Setting Git user email...'",
      "    git config --global user.email '${var.github.username}@users.noreply.github.com'",
      "else",
      "    echo 'Git user email already configured: '$(git config --global --get user.email)",
      "fi",

      "if [ -z \"$(git config --global --get credential.helper)\" ]; then",
      "    echo 'Setting Git credential helper...'",
      "    git config --global credential.helper store",
      "else",
      "    echo 'Git credential helper already configured: '$(git config --global --get credential.helper)",
      "fi",

      "if [ ! -f ~/.git-credentials ]; then",
      "    echo 'Setting up Git credentials...'",
      "    echo 'https://${var.github.username}:${var.github.token}@github.com' > ~/.git-credentials",
      "    chmod 600 ~/.git-credentials",
      "else",
      "    echo 'Git credentials file already exists'",
      "    chmod 600 ~/.git-credentials",
      "fi"
    ]
  }

  provisioner "remote-exec" {
    inline = [
      "if ! command -v docker >/dev/null 2>&1 && ! which docker >/dev/null 2>&1 && ! [ -x /usr/bin/docker ] && ! [ -x /usr/local/bin/docker ]; then",

      "   echo 'Docker not found. Installing Docker...'",
      "   for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do sudo apt-get remove $pkg; done",

      "   sudo apt-get update",
      "   sudo apt-get install -y ca-certificates curl",

      "   sudo mkdir -p /etc/apt/keyrings",
      "   sudo install -m 0755 -d /etc/apt/keyrings",
      "   sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc",
      "   sudo chmod a+r /etc/apt/keyrings/docker.asc",

      "   echo \"deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null",
      "   sudo apt-get update",

      "   sudo apt-get -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin",

      "   sudo groupadd docker",
      "   sudo usermod -aG docker $USER",

      "   sudo systemctl start docker",
      "   sudo systemctl enable docker",

      "   echo 'Docker installation completed successfully'",
      "else",
      "   echo 'Docker is already installed. Skipping installation.'",
      "   docker --version",
      "fi"
    ]
  }
}

resource "null_resource" "cluster_initialization" {
  depends_on = [null_resource.preflight]

  for_each = local.master_nodes

  connection {
    type        = "ssh"
    host        = each.value.ssh_server
    port        = each.value.ssh_port
    user        = each.value.ssh_username
    private_key = file(each.value.ssh_private_key_path)
    password    = each.value.ssh_password
    timeout     = "2m"
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Checking if Kubernetes is already installed...'",

      "if command -v k3s >/dev/null 2>&1 || [ -f /usr/local/bin/k3s ] || systemctl is-active --quiet k3s 2>/dev/null; then",
      "    echo 'ERROR: Kubernetes (K3s) is already installed on this system'",
      "    echo 'Please uninstall existing K3s installation before proceeding'",
      "    echo 'Run: sudo /usr/local/bin/k3s-uninstall.sh'",
      "    exit 1",
      "fi",

      "echo 'No existing Kubernetes installation found. Proceeding with installation...'",
      "echo 'Initializing Kubernetes cluster...'",

      "curl -fsL https://get.k3s.io | sh -s - server --node-name ${each.key} --cluster-init",

      "sudo systemctl enable k3s",
      "sudo systemctl start k3s",

      "echo 'Kubernetes cluster initialization completed successfully'",
    ]
  }

  provisioner "remote-exec" {
    inline = [
      "sudo cat /var/lib/rancher/k3s/server/node-token > /tmp/node-token",
      "sudo chmod 644 /tmp/node-token",
      "sudo cp /etc/rancher/k3s/k3s.yaml /tmp/kubeconfig",
      "sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config",
      "sudo chmod 644 /etc/rancher/k3s/k3s.yaml",
      "sudo chmod 644 /tmp/kubeconfig",
      "sudo chmod 644 ~/.kube/config",
      "sudo sed -i 's/127.0.0.1/${each.value.ssh_server}/g' /tmp/kubeconfig",
      "if ! grep -q 'export KUBECONFIG=~/.kube/config' ~/.profile; then echo 'export KUBECONFIG=~/.kube/config' >> ~/.profile; fi",
    ]
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Install helm...'",

      "curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3",
      "chmod 700 get_helm.sh",
      "./get_helm.sh",
    ]
  }
}

resource "null_resource" "get_cluster_token" {
  depends_on = [null_resource.cluster_initialization]

  for_each = local.master_nodes

  connection {
    type        = "ssh"
    host        = each.value.ssh_server
    port        = each.value.ssh_port
    user        = each.value.ssh_username
    private_key = file(each.value.ssh_private_key_path)
    password    = each.value.ssh_password
    timeout     = "2m"
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Retrieving Kubernetes cluster token...'",

      "sudo cat /var/lib/rancher/k3s/server/node-token > ~/k3s_token.txt",

      "echo 'Kubernetes cluster token retrieved successfully'",
    ]
  }

  provisioner "local-exec" {
    command = "scp -o StrictHostKeyChecking=no -i ${each.value.ssh_private_key_path} -P ${each.value.ssh_port} ${each.value.ssh_username}@${each.value.ssh_server}:~/k3s_token.txt ./k3s_token.txt"
  }
}

resource "null_resource" "agent_initialization" {
  depends_on = [null_resource.get_cluster_token]

  for_each = local.agent_nodes

  connection {
    type        = "ssh"
    host        = each.value.ssh_server
    port        = each.value.ssh_port
    user        = each.value.ssh_username
    private_key = file(each.value.ssh_private_key_path)
    password    = each.value.ssh_password
    timeout     = "2m"
  }

  provisioner "file" {
    source      = "./k3s_token.txt"
    destination = "/tmp/k3s_token.txt"
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Checking if Kubernetes is already installed...'",

      "if command -v k3s >/dev/null 2>&1 || [ -f /usr/local/bin/k3s ] || systemctl is-active --quiet k3s-agent 2>/dev/null || systemctl is-active --quiet k3s 2>/dev/null; then",
      "    echo 'ERROR: Kubernetes (K3s) is already installed on this system'",
      "    echo 'Please uninstall existing K3s installation before proceeding'",
      "    echo 'Run: sudo /usr/local/bin/k3s-agent-uninstall.sh'",
      "    exit 1",
      "fi",

      "echo 'No existing Kubernetes installation found. Proceeding with agent installation...'",
      "echo 'Initializing Kubernetes agent node...'",

      "export K3S_TOKEN=$(cat /tmp/k3s_token.txt | tr -d '\\n')",
      "export K3S_URL=https://${local.first_master.ssh_server}:6443",

      "curl -fsL https://get.k3s.io | K3S_TOKEN=$K3S_TOKEN sh -s - agent --server $K3S_URL --node-name ${each.key}",

      "sudo systemctl enable k3s-agent",
    ]
  }
}

resource "null_resource" "cluster_termination" {
  triggers = {
    initialization_id    = null_resource.cluster_initialization[each.key].id
    ssh_server           = each.value.ssh_server
    ssh_port             = each.value.ssh_port
    ssh_username         = each.value.ssh_username
    ssh_password         = each.value.ssh_password
    ssh_private_key_path = each.value.ssh_private_key_path
  }

  for_each = local.master_nodes

  connection {
    type        = "ssh"
    host        = self.triggers.ssh_server
    port        = self.triggers.ssh_port
    user        = self.triggers.ssh_username
    private_key = file(self.triggers.ssh_private_key_path)
    password    = self.triggers.ssh_password
    timeout     = "2m"
  }

  provisioner "remote-exec" {
    when = destroy
    inline = [
      "echo 'Terminating Kubernetes cluster...'",

      "sudo /usr/local/bin/k3s-uninstall.sh",

      "echo 'Kubernetes cluster terminated successfully'",
    ]
    on_failure = continue
  }
}

resource "null_resource" "agent_termination" {
  triggers = {
    initialization_id    = null_resource.agent_initialization[each.key].id
    ssh_server           = each.value.ssh_server
    ssh_port             = each.value.ssh_port
    ssh_username         = each.value.ssh_username
    ssh_password         = each.value.ssh_password
    ssh_private_key_path = each.value.ssh_private_key_path
  }

  for_each = local.agent_nodes

  connection {
    type        = "ssh"
    host        = self.triggers.ssh_server
    port        = self.triggers.ssh_port
    user        = self.triggers.ssh_username
    private_key = file(self.triggers.ssh_private_key_path)
    password    = self.triggers.ssh_password
    timeout     = "2m"
  }

  provisioner "remote-exec" {
    when = destroy
    inline = [
      "echo 'Terminating Kubernetes agent...'",

      "/usr/local/bin/k3s-agent-uninstall.sh",
    ]
    on_failure = continue
  }
}

output "k3s_server_url" {
  description = "K3s server API endpoint URL"
  value = {
    for key, server in local.master_nodes : key => "https://${server.ssh_server}:6443"
  }
}

output "kubeconfig_path" {
  description = "Path to kubeconfig file on the server"
  value       = "~/.kube/config"
}

output "cluster_endpoints" {
  description = "Kubernetes cluster endpoints"
  value = {
    for key, server in var.servers : key => server.ssh_server
  }
}

output "master_servers" {
  description = "Master servers (K3s control plane nodes)"
  value = {
    for key, server in local.master_nodes : key => server.ssh_server
  }
}

output "agent_servers" {
  description = "Agent servers (K3s worker nodes)"
  value = {
    for key, server in local.agent_nodes : key => server.ssh_server
  }
}
