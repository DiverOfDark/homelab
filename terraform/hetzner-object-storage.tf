# Off-site backup storage on Hetzner Object Storage, in two locations.
#
# A bucket lives in one data center and Hetzner does not replicate it anywhere
# else, so every backup bucket exists twice:
#   - hel1 (Helsinki) is written to: Velero's "hetzner" BackupStorageLocation
#     and the cnpg-offsite-sync CronJob.
#   - fsn1 (Falkenstein) holds the copy: hetzner-offsite-mirror copies the
#     Velero bucket there from inside Hetzner's network, and cnpg-offsite-sync
#     writes the CNPG backups to both locations itself.
# Bucket names are unique across all of Hetzner, hence the location suffix.
# A new bucket can answer NoSuchBucket to part of the requests for its first
# 20 minutes (seen in hel1 on 2026-12-19), so let it settle before first use.
#
# S3 credentials can only be made by hand: Hetzner Console -> the project ->
# Security -> S3 credentials -> Generate credentials (the secret key is shown
# once). One pair is valid for every bucket of the project. Store it with
#   bao kv put secret/hetzner/object-storage access_key=... secret_key=...
# The workloads read the same secret through ESO.
ephemeral "vault_kv_secret_v2" "hetzner_object_storage" {
  mount = "secret"
  name  = "hetzner/object-storage"
}

# Hetzner rejects requests that are signed for another region than the
# location's own name. s3_compat_mode: it is Ceph, not MinIO.
provider "minio" {
  alias          = "hel1"
  minio_server   = "hel1.your-objectstorage.com"
  minio_region   = "hel1"
  minio_user     = ephemeral.vault_kv_secret_v2.hetzner_object_storage.data["access_key"]
  minio_password = ephemeral.vault_kv_secret_v2.hetzner_object_storage.data["secret_key"]
  minio_ssl      = true
  s3_compat_mode = true
}

provider "minio" {
  alias          = "fsn1"
  minio_server   = "fsn1.your-objectstorage.com"
  minio_region   = "fsn1"
  minio_user     = ephemeral.vault_kv_secret_v2.hetzner_object_storage.data["access_key"]
  minio_password = ephemeral.vault_kv_secret_v2.hetzner_object_storage.data["secret_key"]
  minio_ssl      = true
  s3_compat_mode = true
}

# Velero: backup metadata under backups/, one Kopia repository per namespace
# under kopia/. Velero owns the bucket root and goes Unavailable on any unknown
# top-level directory, so nothing else may write here.
resource "minio_s3_bucket" "velero_hel1" {
  provider = minio.hel1
  bucket   = "diverofdark-homelab-velero-hel1"
  acl      = "private"
}

resource "minio_s3_bucket" "velero_fsn1" {
  provider = minio.fsn1
  bucket   = "diverofdark-homelab-velero-fsn1"
  acl      = "private"
}

# Off-site copies of the CNPG backups, <ns>/<cluster>/ as on yggdrasil.
resource "minio_s3_bucket" "cnpg_hel1" {
  provider = minio.hel1
  bucket   = "diverofdark-homelab-cnpg-hel1"
  acl      = "private"
}

resource "minio_s3_bucket" "cnpg_fsn1" {
  provider = minio.fsn1
  bucket   = "diverofdark-homelab-cnpg-fsn1"
  acl      = "private"
}
