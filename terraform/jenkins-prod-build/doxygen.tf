# HTTPS load balancers for the doxygen sites. The certificates become active only
# after DNS points at the new addresses. Made only for the doxygen buckets in copied_buckets.
locals {
  doxygen_sites = {
    for bucket, host in {
      doxygen     = "doxygen.lsst.cloud"
      doxygen-dev = "doxygen-dev.lsst.cloud"
    } : bucket => host if contains(var.copied_buckets, bucket)
  }
}

resource "google_compute_global_address" "doxygen" {
  for_each = local.doxygen_sites

  name        = each.key
  description = each.value

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

resource "google_compute_backend_bucket" "doxygen" {
  for_each = local.doxygen_sites

  name        = "${each.key}-backend"
  bucket_name = google_storage_bucket.copied[each.key].name
  enable_cdn  = true

  cdn_policy {
    cache_mode         = "CACHE_ALL_STATIC"
    client_ttl         = 3600
    default_ttl        = 3600
    max_ttl            = 86400
    negative_caching   = true
    serve_while_stale  = 86400
    request_coalescing = true
  }
}

resource "google_compute_url_map" "doxygen" {
  for_each = local.doxygen_sites

  name            = "${each.key}-map"
  default_service = google_compute_backend_bucket.doxygen[each.key].id
}

resource "google_compute_managed_ssl_certificate" "doxygen" {
  for_each = local.doxygen_sites

  name = "${each.key}-cert"
  managed {
    domains = [each.value]
  }

  depends_on = [google_project_service.apis]
}

resource "google_compute_target_https_proxy" "doxygen" {
  for_each = local.doxygen_sites

  name             = "${each.key}-https"
  url_map          = google_compute_url_map.doxygen[each.key].id
  ssl_certificates = [google_compute_managed_ssl_certificate.doxygen[each.key].id]
}

resource "google_compute_global_forwarding_rule" "doxygen" {
  for_each = local.doxygen_sites

  name                  = "${each.key}-forwarding-rule"
  load_balancing_scheme = "EXTERNAL"
  target                = google_compute_target_https_proxy.doxygen[each.key].id
  ip_address            = google_compute_global_address.doxygen[each.key].address
  ip_protocol           = "TCP"
  port_range            = "443"
}
