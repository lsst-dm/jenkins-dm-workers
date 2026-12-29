resource "google_compute_network" "jenkins" {
  name                    = "jenkins"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  depends_on = [google_project_service.apis]
}

resource "google_compute_subnetwork" "jenkins" {
  name                     = "jenkins"
  region                   = var.region
  network                  = google_compute_network.jenkins.id
  ip_cidr_range            = "10.10.0.0/20"
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.224.0.0/14"
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.228.0.0/20"
  }
}

# Nodes have no public IPs. All outbound traffic leaves from this one address.
resource "google_compute_address" "nat" {
  name   = "nat-exit-1"
  region = var.region

  depends_on = [google_project_service.apis]
}

resource "google_compute_router" "jenkins" {
  name    = "jenkins"
  region  = var.region
  network = google_compute_network.jenkins.id
}

resource "google_compute_router_nat" "jenkins" {
  name                               = "jenkins"
  router                             = google_compute_router.jenkins.name
  region                             = var.region
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
  nat_ip_allocate_option             = "MANUAL_ONLY"
  nat_ips                            = [google_compute_address.nat.self_link]

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# GKE opens 443 and 10250 from the control plane to the nodes by itself. The
# OpenBao injector webhook listens on 8080.
resource "google_compute_firewall" "control_plane_to_webhooks" {
  name          = "gke-control-plane-to-webhooks"
  network       = google_compute_network.jenkins.id
  description   = "GKE control plane to the OpenBao injector webhook"
  source_ranges = [local.control_plane_cidr]

  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }
}

# The ingresses look these up by name, so the names must not change.
resource "google_compute_global_address" "ingress" {
  for_each = {
    jenkins        = "ci.lsst.cloud"
    jenkins-dev    = "ci-dev.lsst.cloud"
    vault-external = "ci-vault.lsst.cloud"
    sonarqube      = "ci-sonarqube.lsst.cloud"
  }

  name        = each.key
  description = each.value

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}
