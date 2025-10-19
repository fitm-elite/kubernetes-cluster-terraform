variable "github" {
    description = "GitHub configuration for accessing private repositories."
    type = object({
        username = string
        token    = string
    })
}

variable "servers" {
    description = "Servers in the kubernetes cluster"
    type = map(
        object({
            role                 = string # "master" or "agent"
            ssh_server           = string
            ssh_port             = number
            ssh_username         = string
            ssh_password         = string
            ssh_private_key_path = string
        })
    )
}
