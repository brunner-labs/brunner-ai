# -----------------------------------------------------------------------------
# OCI Always Free Tier Quotas & $1 Monthly Spend Guardrails
# -----------------------------------------------------------------------------
# Designed for Pay-As-You-Go (PAYG) accounts staying strictly within OCI Always
# Free limits:
#   - Ampere A1 CPU    : 2 OCPUs total across tenancy
#   - Ampere A1 Memory : 12 GB RAM total across tenancy
#   - Block Storage    : 200 GB total across all boot + block volumes
#   - Monthly Budget   : $1 USD actual + forecast email alerts across tenancy

resource "oci_limits_quota" "free_tier_guardrails" {
  count = var.enable_free_tier_quotas ? 1 : 0

  compartment_id = var.oci_tenancy_ocid
  name           = "${var.project_name}-free-tier-quotas"
  description    = "Caps Ampere A1 CPU, memory, and block storage at OCI Always Free Tier limits."

  statements = [
    "set compute-core quota standard-a1-core-count to ${var.free_tier_max_a1_ocpus} in tenancy",
    "set compute-memory quota standard-a1-memory-count to ${var.free_tier_max_a1_memory_gb} in tenancy",
    "set block-storage quota total-storage-gb to ${var.free_tier_max_storage_gb} in tenancy",
  ]
}

resource "oci_budget_budget" "monthly_guardrail" {
  count = var.enable_budget_alerts ? 1 : 0

  compartment_id = var.oci_tenancy_ocid
  display_name   = "${var.project_name}-free-tier-budget"
  description    = format("Alerts immediately if monthly tenancy spend exceeds $%v USD.", var.budget_amount_usd)
  amount         = var.budget_amount_usd
  reset_period   = "MONTHLY"
  target_type    = "COMPARTMENT"
  targets        = [var.oci_tenancy_ocid]
}

resource "oci_budget_alert_rule" "actual_spend" {
  count = var.enable_budget_alerts && var.budget_alert_emails != "" ? 1 : 0

  budget_id      = oci_budget_budget.monthly_guardrail[0].id
  display_name   = "${var.project_name}-actual-spend-alert"
  description    = format("Email alert when actual monthly OCI spend reaches $%v USD.", var.budget_amount_usd)
  type           = "ACTUAL"
  threshold      = var.budget_amount_usd
  threshold_type = "ABSOLUTE"
  recipients     = var.budget_alert_emails
  message        = format("ALERT: Actual OCI monthly spend has reached $%v USD. Check OCI Cost Analysis for resources outside Always Free limits.", var.budget_amount_usd)
}

resource "oci_budget_alert_rule" "forecast_spend" {
  count = var.enable_budget_alerts && var.budget_alert_emails != "" ? 1 : 0

  budget_id      = oci_budget_budget.monthly_guardrail[0].id
  display_name   = "${var.project_name}-forecast-spend-alert"
  description    = format("Early warning when forecasted monthly OCI spend reaches $%v USD.", var.budget_amount_usd)
  type           = "FORECAST"
  threshold      = var.budget_amount_usd
  threshold_type = "ABSOLUTE"
  recipients     = var.budget_alert_emails
  message        = format("EARLY WARNING: Forecasted OCI monthly spend is projected to reach $%v USD. Review running resources in OCI Console.", var.budget_amount_usd)
}
