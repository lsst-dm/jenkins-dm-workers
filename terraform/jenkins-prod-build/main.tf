terraform {
  required_version = ">= 1.11.3"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~>7.12.0"
    }
  }

  # Created by hand before the first init (see README.md)
  backend "gcs" {
    bucket = "jenkins-prod-build-tf-state"
    prefix = "terraform/state"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

resource "google_project_service" "apis" {
  for_each = toset([
    "artifactregistry.googleapis.com",
    "cloudkms.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "secretmanager.googleapis.com",
    "storage.googleapis.com",
    "storagetransfer.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}
