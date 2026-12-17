resource "oci_core_vcn" "lab" {
  compartment_id = var.oci_compartment_ocid
  cidr_blocks    = [var.vcn_cidr]
  display_name   = "${var.project_name}-vcn"
  dns_label      = replace(var.project_name, "-", "")
}

resource "oci_core_internet_gateway" "lab" {
  compartment_id = var.oci_compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "${var.project_name}-igw"
  enabled        = true
}

resource "oci_core_route_table" "public" {
  compartment_id = var.oci_compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "${var.project_name}-rt"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.lab.id
    description       = "Outbound internet via Internet Gateway (Always Free; no NAT Gateway required)"
  }
}

resource "oci_core_security_list" "lab" {
  compartment_id = var.oci_compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "${var.project_name}-seclist"

  # Allow all outbound traffic (apt, Docker Hub, OpenRouter API, Tailscale control plane & DERP).
  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
    stateless   = false
    description = "Allow outbound internet access"
  }

  # Standard Path MTU Discovery ICMP (RFC 1191).
  ingress_security_rules {
    protocol    = "1" # ICMP
    source      = "0.0.0.0/0"
    stateless   = false
    description = "Allow Path MTU Discovery (ICMP type 3 code 4)"

    icmp_options {
      type = 3
      code = 4
    }
  }

  # Optional direct Tailscale WireGuard UDP peering (silent drop for unauthenticated packets).
  # Zero TCP or application ports are opened to the public internet.
  dynamic "ingress_security_rules" {
    for_each = var.allow_tailscale_direct_udp ? [1] : []
    content {
      protocol    = "17" # UDP
      source      = "0.0.0.0/0"
      stateless   = false
      description = "Tailscale WireGuard direct peer-to-peer UDP"

      udp_options {
        min = 41641
        max = 41641
      }
    }
  }

  # Optional break-glass SSH (disabled by default; Tailscale SSH is the primary path).
  dynamic "ingress_security_rules" {
    for_each = var.emergency_ssh_cidr != "" ? [var.emergency_ssh_cidr] : []
    content {
      protocol    = "6" # TCP
      source      = ingress_security_rules.value
      stateless   = false
      description = "Emergency break-glass SSH"

      tcp_options {
        min = 22
        max = 22
      }
    }
  }
}

resource "oci_core_subnet" "public" {
  compartment_id             = var.oci_compartment_ocid
  vcn_id                     = oci_core_vcn.lab.id
  cidr_block                 = var.subnet_cidr
  display_name               = "${var.project_name}-subnet"
  dns_label                  = "lab"
  route_table_id             = oci_core_route_table.public.id
  security_list_ids          = [oci_core_security_list.lab.id]
  prohibit_public_ip_on_vnic = false
}
