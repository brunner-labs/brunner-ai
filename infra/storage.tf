# 75 GB persistent block volume holding all Hermes Agent state (memories, skills,
# sessions, config), n8n workflows/credentials/DB, and local backups.
# Protected with prevent_destroy so recreating or upgrading the 50 GB boot VM
# never wipes user data.
resource "oci_core_volume" "data" {
  availability_domain = local.availability_domain
  compartment_id      = var.oci_compartment_ocid
  display_name        = "${var.project_name}-data"
  size_in_gbs         = var.data_volume_size_gb
  vpus_per_gb         = 10

  # Wait until the compute instance succeeds before creating the block volume so
  # OCI Ampere A1 "Out of host capacity" retries across Availability Domains do
  # not leave behind an orphaned volume protected by prevent_destroy.
  depends_on = [oci_core_instance.lab]

  lifecycle {
    prevent_destroy = true
  }
}

resource "oci_core_volume_attachment" "data" {
  attachment_type                     = "paravirtualized"
  instance_id                         = oci_core_instance.lab.id
  volume_id                           = oci_core_volume.data.id
  device                              = "/dev/oracleoci/oraclevdb"
  display_name                        = "${var.project_name}-data-attachment"
  is_pv_encryption_in_transit_enabled = false
}
