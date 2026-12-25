# Cloud Armor policy for the Jenkins controllers (ci.lsst.cloud and ci-dev.lsst.cloud).
#
# Blocks the unauthenticated SCM webhook endpoints at the load balancer. We do not
# use GitHub or Bitbucket webhooks, and /github-webhook/ was used to start the seed
# job as SYSTEM through the github-checks "rerun" handler (DM-57541).
#
# The GKE ingress controller owns the backend services, so this policy is attached
# through the BackendConfig "jenkins-backendconfig" (spec.securityPolicy.name),
# not here. That BackendConfig exists in both the jenkins and jenkins-dev namespaces.
resource "google_compute_security_policy" "jenkins_block_webhooks" {
  name        = "jenkins-block-webhooks"
  description = "Block unauthenticated SCM webhook endpoints on Jenkins (DM-57541)"
  project     = "prompt-proto"
  type        = "CLOUD_ARMOR"

  rule {
    action      = "deny(404)"
    priority    = 1000
    description = "Deny /github-webhook/ and /bitbucket-scmsource-hook/"
    # Start in preview (log only). Check the load balancer logs for
    # jsonPayload.previewSecurityPolicy, then set to false to enforce.
    preview = true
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
}
