# Buckets copied from the old project. Bucket names are global and the old ones are
# still taken, so each new name is the old one with the project ID in front.
resource "google_storage_bucket" "copied" {
  for_each = var.copied_buckets

  name                        = "${var.project_id}-${each.key}"
  location                    = "US"
  uniform_bucket_level_access = true

  # Deleted or overwritten files can be restored for 31 days
  soft_delete_policy {
    retention_duration_seconds = 2678400
  }

  dynamic "website" {
    for_each = startswith(each.key, "doxygen") ? [1] : []
    content {
      main_page_suffix = "index.html"
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

resource "google_storage_bucket_iam_member" "public" {
  for_each = var.public_buckets

  bucket = google_storage_bucket.copied[each.key].name
  role   = "roles/storage.objectViewer"
  member = "allUsers"
}

resource "google_storage_bucket_iam_member" "eups_dev" {
  for_each = var.copied_buckets

  bucket = google_storage_bucket.copied[each.key].name
  role   = "roles/storage.objectUser"
  member = google_service_account.eups_dev.member
}

# Starts empty: the old cache is not copied, and builds fill it again.
resource "google_storage_bucket" "lsstsw_cache" {
  name                        = "${var.project_id}-eups-lsstsw-cache"
  location                    = "US"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      age = 15
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_storage_bucket_iam_member" "lsstsw_cache" {
  bucket = google_storage_bucket.lsstsw_cache.name
  role   = "roles/storage.objectUser"
  member = google_service_account.eups_dev.member
}

# --- Copy from the old project ---

data "google_storage_transfer_project_service_account" "default" {
  depends_on = [google_project_service.apis]
}

resource "google_storage_bucket_iam_member" "transfer_write" {
  for_each = merge(
    { for k, b in google_storage_bucket.copied : k => b.name },
    { eups-backup = google_storage_bucket.eups_backup.name },
  )

  bucket = each.value
  role   = "roles/storage.legacyBucketWriter"
  member = "serviceAccount:${data.google_storage_transfer_project_service_account.default.email}"
}

resource "google_storage_bucket_iam_member" "transfer_read" {
  for_each = merge(
    { for k, b in google_storage_bucket.copied : k => b.name },
    { eups-backup = google_storage_bucket.eups_backup.name },
  )

  bucket = each.value
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${data.google_storage_transfer_project_service_account.default.email}"
}

# No schedule, so each job runs only when started by hand (see README.md).
resource "google_storage_transfer_job" "copy" {
  for_each = var.copied_buckets

  description = "Copy ${each.key} as it was before ${var.copy_cutoff}"

  transfer_spec {
    gcs_data_source {
      bucket_name = each.key
    }
    gcs_data_sink {
      bucket_name = google_storage_bucket.copied[each.key].name
    }
    object_conditions {
      last_modified_before = var.copy_cutoff
    }
    transfer_options {
      delete_objects_from_source_after_transfer = false
      delete_objects_unique_in_sink             = false
      metadata_options {
        # Keeps the original upload date, as the copy's custom time
        time_created = "TIME_CREATED_PRESERVE_AS_CUSTOM_TIME"
      }
    }
  }

  depends_on = [
    google_storage_bucket_iam_member.transfer_write,
    google_storage_bucket_iam_member.transfer_read,
  ]
}

# --- Nightly backup of the EUPS releases ---

resource "google_storage_bucket" "eups_backup" {
  name                        = "${var.project_id}-eups-backup"
  location                    = "US"
  storage_class               = "ARCHIVE"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      days_since_noncurrent_time = 90
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

resource "google_storage_transfer_job" "eups_backup" {
  description = "Nightly backup of the EUPS releases"

  transfer_spec {
    gcs_data_source {
      bucket_name = google_storage_bucket.copied["eups-prod"].name
    }
    gcs_data_sink {
      bucket_name = google_storage_bucket.eups_backup.name
    }
  }

  schedule {
    schedule_start_date {
      year  = 2027
      month = 1
      day   = 1
    }
    start_time_of_day {
      hours   = 16
      minutes = 0
      seconds = 0
      nanos   = 0
    }
    repeat_interval = "86400s"
  }

  depends_on = [
    google_storage_bucket_iam_member.transfer_write,
    google_storage_bucket_iam_member.transfer_read,
  ]
}
