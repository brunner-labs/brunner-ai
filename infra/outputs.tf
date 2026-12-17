# All outputs containing OCI OCIDs, IPs, or hostnames are marked sensitive so
# public GitHub Actions workflow logs never expose account-identifying values.

output "instance_id" {
  description = "OCID of the AI lab compute instance."
  value       = oci_core_instance.lab.id
  sensitive   = true
}

output "data_volume_id" {
  description = "OCID of the 75 GB persistent block volume."
  value       = oci_core_volume.data.id
  sensitive   = true
}

output "vcn_id" {
  description = "OCID of the dedicated AI lab VCN."
  value       = oci_core_vcn.lab.id
  sensitive   = true
}

output "instance_private_ip" {
  description = "Private IP inside the OCI VCN."
  value       = oci_core_instance.lab.private_ip
  sensitive   = true
}

output "instance_public_ip" {
  description = "Egress public IP (all inbound application ports are blocked; access is Tailscale-only)."
  value       = oci_core_instance.lab.public_ip
  sensitive   = true
}

output "instance_shape_summary" {
  description = "Non-identifying resource sizing confirmation."
  value = {
    shape               = oci_core_instance.lab.shape
    ocpus               = var.instance_ocpus
    memory_gb           = var.instance_memory_gb
    boot_volume_size_gb = var.boot_volume_size_gb
    data_volume_size_gb = var.data_volume_size_gb
  }
}
