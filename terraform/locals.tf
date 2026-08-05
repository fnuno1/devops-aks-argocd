# =============================================================================
# locals.tf
# PURPOSE: Computed values derived from variables. Define once, use everywhere.
#
# WHY LOCALS:
#   - Avoids repeating the same string interpolation across multiple files
#   - Makes naming consistent — change the pattern in one place, it updates everywhere
#   - Keeps resource blocks clean and readable
#
# LOCALS vs VARIABLES:
#   - variables.tf = inputs (set by the user/pipeline)
#   - locals.tf    = computed values (derived from inputs, not set externally)
# =============================================================================

locals {
  # ---------------------------------------------------------------------------
  # NAMING PREFIX
  # Used as a prefix on most resource names.
  # Pattern: {project}-{environment} e.g. "aksargocd-dev"
  # ---------------------------------------------------------------------------
  name_prefix = "${var.project}-${var.environment}"

  # ---------------------------------------------------------------------------
  # COMMON TAGS
  # Merges the base tags variable with computed overrides.
  # This ensures the Environment tag always reflects var.environment,
  # even if the tags variable default wasn't updated in tfvars.
  # ---------------------------------------------------------------------------
  common_tags = merge(var.tags, {
    Environment = var.environment
    ManagedBy   = "Terraform"
  })

  # ---------------------------------------------------------------------------
  # ACR NAME
  # ACR names must be alphanumeric only (no hyphens), 5-50 chars,
  # and globally unique across all of Azure.
  # We strip hyphens from the prefix to satisfy the naming constraint.
  # ---------------------------------------------------------------------------
  acr_name = "acr${replace(local.name_prefix, "-", "")}"
  # Result: "acraksargocddev"

  # ---------------------------------------------------------------------------
  # AKS DNS PREFIX
  # Used in the cluster's public FQDN. Must be unique within the Azure region.
  # Lowercase alphanumeric and hyphens only, 2-45 chars.
  # ---------------------------------------------------------------------------
  aks_dns_prefix = local.name_prefix
  # Result: "aksargocd-dev"
}
