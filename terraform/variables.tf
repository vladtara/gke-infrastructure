variable "GOOGLE_PROJECT" {
  description = "GCP project ID. The checked-in example is for planning only."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.GOOGLE_PROJECT))
    error_message = "Supply a valid Google Cloud project ID."
  }
}

variable "GOOGLE_REGION" {
  description = "GCP region containing the cluster zone."
  type        = string
}

variable "GOOGLE_ZONE" {
  description = "One zone, so node_count is the total size of this pool."
  type        = string
  validation {
    condition     = startswith(var.GOOGLE_ZONE, "${var.GOOGLE_REGION}-") && can(regex("-[a-z]$", var.GOOGLE_ZONE))
    error_message = "The cluster zone must belong to GOOGLE_REGION."
  }
}

variable "GKE_NUM_NODES" {
  description = "Number of workers in this cost-limited lab."
  type        = number
  validation {
    condition     = contains([1, 2, 3], var.GKE_NUM_NODES)
    error_message = "Select one, two or three workers."
  }
}

variable "GKE_MACHINE_TYPE" {
  description = "On-demand Compute Engine machine type."
  type        = string
}

variable "GKE_CLUSTER_NAME" {
  description = "Unique name for this disposable GKE cluster."
  type        = string
}
