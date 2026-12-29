# Pool names are used by agents-yaml/compute-classes, the static agents and the Helm
# values, so renaming one means changing those too.

locals {
  worker_zones = [
    "us-central1-a",
    "us-central1-b",
    "us-central1-c",
    "us-central1-f",
  ]

  # The order pods try these pools in is set by the ComputeClasses, not here. Every
  # machine type must accept hyperdisk-balanced, which the agents' /j volume uses.
  worker_pools = {
    jenkins-workers-c4d            = { machine_type = "c4d-standard-32", arch = "x86" }
    jenkins-workers-c4-fallback    = { machine_type = "c4-standard-32", arch = "x86" }
    jenkins-workers-n4-fallback    = { machine_type = "n4-standard-32", arch = "x86" }
    jenkins-workers-multiarch-c4a  = { machine_type = "c4a-standard-32", arch = "arm" }
    jenkins-workers-n4a-fallback   = { machine_type = "n4a-standard-32", arch = "arm" }
    jenkins-workers-n4a64-fallback = { machine_type = "n4a-highmem-64", arch = "arm" }
  }

  # What a node may do is decided by the node service account's roles.
  node_oauth_scopes = ["https://www.googleapis.com/auth/cloud-platform"]
}

# Runs the controllers, OpenBao, SonarQube and cluster services.
resource "google_container_node_pool" "controls" {
  name     = "jenkins-controls-standard"
  cluster  = google_container_cluster.jenkins.id
  location = google_container_cluster.jenkins.location
  node_locations = [
    "us-central1-a",
    "us-central1-c",
  ]

  # Per zone, like the limits below
  initial_node_count = 1
  autoscaling {
    min_node_count = 0
    max_node_count = 3
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = "n2-standard-4"
    disk_type       = "pd-balanced"
    disk_size_gb    = 100
    image_type      = "COS_CONTAINERD"
    service_account = google_service_account.nodes.email
    oauth_scopes    = local.node_oauth_scopes
    metadata = {
      "disable-legacy-endpoints" = "true"
    }

    shielded_instance_config {
      enable_integrity_monitoring = true
      enable_secure_boot          = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }

  upgrade_settings {
    strategy        = "SURGE"
    max_surge       = 1
    max_unavailable = 0
  }

  lifecycle {
    ignore_changes = [initial_node_count]
  }
}

resource "google_container_node_pool" "workers" {
  for_each = local.worker_pools

  name           = each.key
  cluster        = google_container_cluster.jenkins.id
  location       = google_container_cluster.jenkins.location
  node_locations = local.worker_zones

  # Start empty. This number is per zone, and the autoscaler adds nodes on demand.
  initial_node_count = 0
  autoscaling {
    total_min_node_count = 0
    total_max_node_count = 8
    location_policy      = "ANY"
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = each.value.machine_type
    disk_type       = "hyperdisk-balanced"
    disk_size_gb    = 900
    image_type      = "COS_CONTAINERD"
    service_account = google_service_account.nodes.email
    oauth_scopes    = local.node_oauth_scopes
    labels = {
      "worktype"                       = "workers"
      "cloud.google.com/compute-class" = "jenkins-workers-${each.value.arch}"
    }
    resource_labels = {
      "worktype" = "workers"
    }
    metadata = {
      "disable-legacy-endpoints" = "true"
    }

    taint {
      key    = "cloud.google.com/compute-class"
      value  = "jenkins-workers-${each.value.arch}"
      effect = "NO_SCHEDULE"
    }

    shielded_instance_config {
      enable_integrity_monitoring = true
      enable_secure_boot          = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }

  upgrade_settings {
    strategy        = "SURGE"
    max_surge       = 1
    max_unavailable = 0
  }

  lifecycle {
    ignore_changes = [initial_node_count]
  }
}

# One reserved arm node for the nightly (ComputeClass jenkins-workers-arm-reserved).
resource "google_compute_reservation" "arm" {
  count = var.enable_arm_reservation ? 1 : 0

  name                          = "jenkins-c4a-standard-32"
  description                   = "Jenkins nightly aarch64 capacity floor. Review 2027-04-09."
  zone                          = "us-central1-b"
  specific_reservation_required = true

  specific_reservation {
    count = 1
    instance_properties {
      machine_type = "c4a-standard-32"
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_container_node_pool" "arm_reserved" {
  count = var.enable_arm_reservation ? 1 : 0

  name               = "jenkins-workers-c4a-reserved"
  cluster            = google_container_cluster.jenkins.id
  location           = google_container_cluster.jenkins.location
  node_locations     = [google_compute_reservation.arm[0].zone]
  initial_node_count = 0

  autoscaling {
    total_min_node_count = 0
    total_max_node_count = 1
    location_policy      = "ANY"
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = "c4a-standard-32"
    disk_type       = "hyperdisk-balanced"
    disk_size_gb    = 900
    image_type      = "COS_CONTAINERD"
    service_account = google_service_account.nodes.email
    oauth_scopes    = local.node_oauth_scopes
    labels = {
      "worktype"                       = "workers"
      "cloud.google.com/compute-class" = "jenkins-workers-arm-reserved"
    }
    metadata = {
      "disable-legacy-endpoints" = "true"
    }

    reservation_affinity {
      consume_reservation_type = "SPECIFIC_RESERVATION"
      key                      = "compute.googleapis.com/reservation-name"
      values                   = [google_compute_reservation.arm[0].name]
    }

    taint {
      key    = "cloud.google.com/compute-class"
      value  = "jenkins-workers-arm-reserved"
      effect = "NO_SCHEDULE"
    }

    shielded_instance_config {
      enable_integrity_monitoring = true
      enable_secure_boot          = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }

  # The reservation has room for one node only, so replace it in place.
  upgrade_settings {
    strategy        = "SURGE"
    max_surge       = 0
    max_unavailable = 1
  }

  lifecycle {
    ignore_changes = [initial_node_count]
  }
}
