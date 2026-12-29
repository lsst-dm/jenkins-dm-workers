resource "google_artifact_registry_repository" "buildcache" {
  repository_id = "buildcache"
  format        = "DOCKER"
  location      = var.region
  description   = "BuildKit registry cache for Jenkins DM image builds"

  depends_on = [google_project_service.apis]
}

resource "google_artifact_registry_repository_iam_member" "buildcache_push" {
  repository = google_artifact_registry_repository.buildcache.name
  location   = google_artifact_registry_repository.buildcache.location
  role       = "roles/artifactregistry.writer"
  member     = google_service_account.registry_push.member
}
