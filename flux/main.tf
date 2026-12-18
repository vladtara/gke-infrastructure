terraform {
  required_version = "= 1.17.3"
  required_providers {
    flux = {
      source  = "fluxcd/flux"
      version = "= 1.10.2"
    }
  }
}

variable "kubeconfig" {
  type        = string
  description = "Absolute path to the dedicated kubeconfig prepared by Rune."
}

variable "context" {
  type        = string
  description = "Exact context expected in the target kubeconfig."
}

variable "target" {
  type        = string
  description = "Isolate the bootstrap path per environment."
  validation {
    condition     = contains(["kind", "gke"], var.target)
    error_message = "Use kind or gke."
  }
}

variable "github_token" {
  description = "Only the local bootstrap process may write to the GitOps repository."
  type        = string
  sensitive   = true
  ephemeral   = true
}

provider "flux" {
  kubernetes = {
    config_path    = var.kubeconfig
    config_context = var.context
  }
  git = {
    url    = "https://github.com/vladtara/kbot-flux.git"
    branch = "main"
    http = {
      username = "x-access-token"
      password = var.github_token
    }
  }
}

resource "flux_bootstrap_git" "kbot" {
  path                    = "clusters/${var.target}"
  interval                = "30s"
  embedded_manifests      = true
  disable_secret_creation = true
  delete_git_manifests    = false
  network_policy          = true
  timeouts = {
    create = "10m"
    update = "10m"
    delete = "5m"
  }
}
