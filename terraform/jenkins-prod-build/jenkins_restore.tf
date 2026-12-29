# Temporary disk with the old Jenkins home, read by
# agents-yaml/prod/restore/jenkins-history.yaml. Never mount it as the live Jenkins
# home. Set jenkins_snapshot to null to delete it once the history is copied.
resource "google_compute_disk" "jenkins_snapshot" {
  count = var.jenkins_snapshot == null ? 0 : 1

  name     = "jenkins-snapshot"
  zone     = var.cluster_zone
  type     = "pd-balanced"
  snapshot = var.jenkins_snapshot

  depends_on = [google_project_service.apis]
}
