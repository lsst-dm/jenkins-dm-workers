variable "project_id" {
  description = "Project that holds the Jenkins cluster."
  type        = string
  default     = "jenkins-prod-build"
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "cluster_zone" {
  description = "Zone of the GKE control plane."
  type        = string
  default     = "us-central1-c"
}

variable "admin_cidrs" {
  description = "Networks allowed to reach the control plane by IP. Leave empty to allow only the IAM-checked DNS endpoint."
  type        = map(string)
  default     = {}

  validation {
    condition     = !contains(values(var.admin_cidrs), "0.0.0.0/0")
    error_message = "Do not open the control plane to the whole internet."
  }
}

variable "jenkins_secret_ids" {
  description = "Secret Manager secrets Jenkins may read. Never add vault-creds: it holds the OpenBao unseal keys."
  type        = set(string)
  default     = ["gs-eups-push"]

  validation {
    condition     = !contains(var.jenkins_secret_ids, "vault-creds")
    error_message = "Jenkins must not be able to read vault-creds."
  }
}

variable "enable_arm_reservation" {
  description = "Reserve one c4a-standard-32 for the nightly. Billed all the time, used or not, so turn it on just before go-live."
  type        = bool
  default     = false
}

variable "copied_buckets" {
  description = "Old buckets to recreate here, each with a copy job that runs only when started by hand."
  type        = set(string)
  default     = ["eups-prod", "doxygen", "doxygen-dev"]

  validation {
    condition = (
      contains(var.copied_buckets, "eups-prod") &&
      length(setsubtract(var.copied_buckets, ["eups-prod", "doxygen", "doxygen-dev"])) == 0
    )
    error_message = "Must include eups-prod; doxygen and doxygen-dev are optional."
  }
}

variable "copy_cutoff" {
  description = "Files uploaded or changed at or after this time are not copied from the old buckets."
  type        = string
  default     = "2026-12-23T00:00:00Z"
}

variable "public_buckets" {
  description = "Copied buckets anyone may read, by old name. Add one only after its copy has been checked."
  type        = set(string)
  default     = []

  validation {
    condition     = length(setsubtract(var.public_buckets, var.copied_buckets)) == 0
    error_message = "Only buckets in copied_buckets can be made public."
  }
}

variable "jenkins_snapshot" {
  description = "Snapshot of the old Jenkins home to copy build history from, or null."
  type        = string
  default     = "projects/prompt-proto/global/snapshots/pvc-jenkins-2026-11-20"
}
