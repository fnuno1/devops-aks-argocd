# =============================================================================
# versions.tf
# PURPOSE: Pins the Terraform CLI version and all provider versions.
#          Version pinning is non-negotiable — unpinned providers can introduce
#          breaking changes silently on the next terraform init.
#
# RULE: Never use "latest" or omit a version constraint.
# =============================================================================

terraform {
  # ---------------------------------------------------------------------------
  # Terraform CLI version constraint.
  # >= 1.9 required for enhanced variable validations.
  # < 2.0 prevents accidental upgrade to a future breaking major version.
  # ---------------------------------------------------------------------------
  required_version = ">= 1.9, < 2.0"

  required_providers {
    # -------------------------------------------------------------------------
    # azurerm — official HashiCorp provider for Azure Resource Manager.
    # Manages all Azure resources: AKS, VNet, ACR, Key Vault, etc.
    # ~> 4.0 means: 4.x only. Will NOT auto-upgrade to 5.x.
    # -------------------------------------------------------------------------
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }

    # -------------------------------------------------------------------------
    # random — generates random suffixes for globally unique resource names
    # (e.g. storage accounts, ACR names must be unique across all of Azure).
    # Cost: free — runs locally, makes no API calls.
    # -------------------------------------------------------------------------
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
