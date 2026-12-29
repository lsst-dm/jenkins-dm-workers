output "ingress_ips" {
  description = "New DNS targets. Change DNS only at cutover."
  value = merge(
    { for a in google_compute_global_address.ingress : a.description => a.address },
    { for a in google_compute_global_address.doxygen : a.description => a.address },
  )
}

output "nat_ip" {
  description = "Outbound address of the cluster, for any external allowlists."
  value       = google_compute_address.nat.address
}

output "get_credentials" {
  value = "gcloud container clusters get-credentials ${google_container_cluster.jenkins.name} --zone ${google_container_cluster.jenkins.location} --project ${var.project_id} --dns-endpoint"
}

output "transfer_service_account" {
  description = "Needs read access to the old buckets (see README.md)."
  value       = data.google_storage_transfer_project_service_account.default.email
}

output "copy_jobs" {
  value = { for k, j in google_storage_transfer_job.copy : k => j.name }
}
