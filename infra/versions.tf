terraform {
  required_version = ">= 1.9.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0.0"
    }
  }

  # Remote state stored in OCI Object Storage via its S3-compatible API.
  # Bucket, key, region, and endpoint are supplied dynamically at init time
  # via -backend-config in GitHub Actions so no account details live in git.
  backend "s3" {
    skip_region_validation      = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    use_path_style              = true
  }

  # OpenTofu native client-side encryption for both state and plan files.
  # State is encrypted locally before leaving the runner to OCI Object Storage.
  encryption {
    key_provider "pbkdf2" "state_key" {
      passphrase = var.state_encryption_passphrase
    }

    method "aes_gcm" "state_cipher" {
      keys = key_provider.pbkdf2.state_key
    }

    state {
      method   = method.aes_gcm.state_cipher
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state_cipher
      enforced = true
    }
  }
}

provider "oci" {
  tenancy_ocid = var.oci_tenancy_ocid
  user_ocid    = var.oci_user_ocid
  fingerprint  = var.oci_fingerprint
  private_key  = var.oci_private_key
  region       = var.oci_region
}
