# Auto-unseal for OpenBao (see helm-charts/openbao/values-openbao.yaml). Losing the key
# makes OpenBao's storage unrecoverable, so neither the ring nor the key may be destroyed.
resource "google_kms_key_ring" "openbao" {
  name     = "openbao-keyring"
  location = "global"

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

resource "google_kms_crypto_key" "openbao_unseal" {
  name     = "openbao-unseal-key"
  key_ring = google_kms_key_ring.openbao.id
  purpose  = "ENCRYPT_DECRYPT"

  lifecycle {
    prevent_destroy = true
  }
}

resource "google_service_account" "openbao" {
  account_id   = "openbao-gsa"
  display_name = "openbao-gsa"
  description  = "OpenBao auto-unseal"

  depends_on = [google_project_service.apis]
}

resource "google_kms_crypto_key_iam_member" "openbao" {
  for_each = toset([
    "roles/cloudkms.cryptoKeyEncrypterDecrypter",
    "roles/cloudkms.viewer",
  ])

  crypto_key_id = google_kms_crypto_key.openbao_unseal.id
  role          = each.value
  member        = google_service_account.openbao.member
}

resource "google_service_account_iam_member" "openbao_workload_identity" {
  service_account_id = google_service_account.openbao.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[vault-openbao/openbao]"

  depends_on = [google_container_cluster.jenkins]
}
