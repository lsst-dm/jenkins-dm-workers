# Blocks the unauthenticated SCM webhook endpoints at the load balancer (DM-57541).
# We do not use GitHub or Bitbucket webhooks. The BackendConfig in the Jenkins Helm
# values attaches this policy by name, so it must exist before Jenkins is deployed.
resource "google_compute_security_policy" "jenkins_block_webhooks" {
  name        = "jenkins-block-webhooks"
  description = "Block unauthenticated SCM webhook endpoints on Jenkins (DM-57541)"
  type        = "CLOUD_ARMOR"

  rule {
    action      = "deny(404)"
    priority    = 1000
    description = "Deny /github-webhook/ and /bitbucket-scmsource-hook/"
    # Enforced. true would only log matches, not block them.
    preview = false
    match {
      expr {
        # Decode and lowercase so encoded or mixed-case variants also match.
        expression = "request.path.urlDecode().lower().contains('github-webhook') || request.path.urlDecode().lower().contains('bitbucket-scmsource-hook')"
      }
    }
  }

  rule {
    action      = "allow"
    priority    = 2147483647
    description = "Default rule: allow everything else"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }

  depends_on = [google_project_service.apis]
}
