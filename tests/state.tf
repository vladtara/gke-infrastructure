# Local-only sentinel for verifying the backend without creating GCP resources.
resource "terraform_data" "probe" {
  input = "gke-state-check"
}

output "sentinel" {
  value = terraform_data.probe.output
}
