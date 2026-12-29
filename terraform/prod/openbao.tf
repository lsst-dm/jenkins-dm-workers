# GCP resources behind OpenBao auto-unseal (see helm-charts/openbao/values-openbao.yaml).
# Losing the key makes OpenBao's storage unrecoverable, so nothing here may be destroyed.

import {
  to = google_kms_key_ring.openbao
  id = "projects/prompt-proto/locations/global/keyRings/openbao-keyring"
}

resource "google_kms_key_ring" "openbao" {
  name     = "openbao-keyring"
  location = "global"
  project  = "prompt-proto"

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = google_kms_crypto_key.openbao_unseal
  id = "projects/prompt-proto/locations/global/keyRings/openbao-keyring/cryptoKeys/openbao-unseal-key"
}

resource "google_kms_crypto_key" "openbao_unseal" {
  name     = "openbao-unseal-key"
  key_ring = google_kms_key_ring.openbao.id
  purpose  = "ENCRYPT_DECRYPT"

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = google_service_account.openbao
  id = "projects/prompt-proto/serviceAccounts/openbao-gsa@prompt-proto.iam.gserviceaccount.com"
}

resource "google_service_account" "openbao" {
  account_id   = "openbao-gsa"
  description  = "openbao-gsa"
  project      = "prompt-proto"
  display_name = "openbao-gsa"

  lifecycle {
    prevent_destroy = true
  }
}
