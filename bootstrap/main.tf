terraform {
  required_version = "= 1.13.11"
  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = "0.13.0"
    }
  }
}

provider "kind" {}

variable "workers" {
  description = "Extra worker nodes. Use 2 for a three-node lab."
  type        = number
  default     = 0
}

# Local verification only. One node for Flux, an OCI registry and an isolated
# GCS-compatible test backend. Budget 2 CPU, 3 GiB RAM and 5 GiB disk.
# No host ports, real cloud credentials or persistent cloud data.
# OpenTofu state stays on the host. Flux owns in-cluster test resources.
resource "kind_cluster" "lab" {
  name            = "np-gke-infrastructure"
  node_image      = "kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5"
  wait_for_ready  = true
  kubeconfig_path = abspath("${path.module}/../.state/kubeconfig")

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"
    node {
      role = "control-plane"
    }
    dynamic "node" {
      for_each = range(var.workers)
      content {
        role = "worker"
      }
    }
  }
}

output "context" {
  description = "Expected kubectl context for this isolated lab."
  value       = kind_cluster.lab.context_name
}
