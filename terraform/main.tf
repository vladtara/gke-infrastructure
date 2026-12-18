terraform {
  required_version = "= 1.17.3"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "= 8.12.0"
    }
  }

  # Supply the existing bucket at init, never credentials.
  backend "gcs" {
    prefix = "terraform/state"
  }
}

module "gke_cluster" {
  source = "github.com/vladtara/tf-google-gke-cluster?ref=4f47aeca02e9f9327d64eeb5de2fecc560198ab1"

  GOOGLE_PROJECT          = var.GOOGLE_PROJECT
  GOOGLE_REGION           = var.GOOGLE_REGION
  GOOGLE_ZONE             = var.GOOGLE_ZONE
  GKE_CLUSTER_NAME        = var.GKE_CLUSTER_NAME
  GKE_POOL_NAME           = "workers"
  GKE_DELETION_PROTECTION = false
  GKE_NUM_NODES           = var.GKE_NUM_NODES
  GKE_MACHINE_TYPE        = var.GKE_MACHINE_TYPE
}

output "cluster_name" {
  value = module.gke_cluster.name
}

output "zone" {
  value = var.GOOGLE_ZONE
}
