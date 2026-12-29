# Used by the nodes themselves instead of the default Compute Engine account, which
# often has Editor on the whole project.
resource "google_service_account" "nodes" {
  account_id   = "jenkins-nodes"
  display_name = "GKE nodes"

  depends_on = [google_project_service.apis]
}

resource "google_project_iam_member" "nodes" {
  project = var.project_id
  role    = "roles/container.defaultNodeServiceAccount"
  member  = google_service_account.nodes.member
}

# The Jenkins controllers run as this account. It keeps its old name so that only the
# project part of the address changes in jenkins-dm-jobs.
resource "google_service_account" "eups_dev" {
  account_id   = "eups-dev"
  display_name = "eups-dev"
  description  = "Jenkins controllers and EUPS/doxygen uploads"

  depends_on = [google_project_service.apis]
}

# The workload identity pool exists only once the cluster does, so the bindings
# below wait for it.
resource "google_service_account_iam_member" "jenkins_workload_identity" {
  for_each = toset(["jenkins/jenkins", "jenkins-dev/jenkins-dev"]) # namespace/service account

  service_account_id = google_service_account.eups_dev.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${each.value}]"

  depends_on = [google_container_cluster.jenkins]
}

# Lets the Jenkins credentials plugin list secrets, but not read their values.
resource "google_project_iam_member" "jenkins_list_secrets" {
  project = var.project_id
  role    = "roles/secretmanager.viewer"
  member  = google_service_account.eups_dev.member
}

resource "google_secret_manager_secret_iam_member" "jenkins_read_secret" {
  for_each = var.jenkins_secret_ids

  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.eups_dev.member
}

# Pushes the BuildKit cache (Jenkins credential google_archive_registry_sa).
resource "google_service_account" "registry_push" {
  account_id   = "jenkins-registry-push"
  display_name = "Jenkins image push"

  depends_on = [google_project_service.apis]
}
