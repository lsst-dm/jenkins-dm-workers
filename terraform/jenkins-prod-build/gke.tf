locals {
  control_plane_cidr = "172.16.0.0/28"
}

resource "google_container_cluster" "jenkins" {
  name                = "jenkins"
  location            = var.cluster_zone
  network             = google_compute_network.jenkins.id
  subnetwork          = google_compute_subnetwork.jenkins.id
  networking_mode     = "VPC_NATIVE"
  deletion_protection = true

  # GKE cannot create a cluster without nodes, so it makes one default node and
  # Terraform deletes that pool straight away. The real pools are in nodepools.tf.
  initial_node_count       = 1
  remove_default_node_pool = true
  node_config {
    service_account = google_service_account.nodes.email

    # The organization refuses VMs without Secure Boot, even this short-lived one
    shielded_instance_config {
      enable_integrity_monitoring = true
      enable_secure_boot          = true
    }
  }

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
    master_ipv4_cidr_block  = local.control_plane_cidr
  }

  # Admins connect through the DNS endpoint, which checks IAM on every request:
  #   gcloud container clusters get-credentials jenkins --dns-endpoint ...
  control_plane_endpoints_config {
    dns_endpoint_config {
      allow_external_traffic = true
    }
  }

  # With no blocks listed, no outside address can use the IP endpoint.
  master_authorized_networks_config {
    gcp_public_cidrs_access_enabled = false

    dynamic "cidr_blocks" {
      for_each = var.admin_cidrs
      content {
        display_name = cidr_blocks.key
        cidr_block   = cidr_blocks.value
      }
    }
  }

  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  addons_config {
    gce_persistent_disk_csi_driver_config {
      enabled = true
    }
    gcs_fuse_csi_driver_config {
      enabled = true
    }
    http_load_balancing {
      disabled = false
    }
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
  }

  # Saturday and Sunday, 18:00 to 02:00 UTC
  maintenance_policy {
    recurring_window {
      start_time = "2024-02-11T18:00:00Z"
      end_time   = "2024-02-12T02:00:00Z"
      recurrence = "FREQ=WEEKLY;BYDAY=SA,SU"
    }
  }

  release_channel {
    channel = "REGULAR"
  }

  lifecycle {
    # Describes only the deleted default pool
    ignore_changes = [node_config]
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.nodes,
    google_compute_router_nat.jenkins,
  ]
}
