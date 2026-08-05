# =============================================================================
# providers.tf
# PURPOSE: Configures the azurerm provider authentication behaviour.
#
# AUTHENTICATION STRATEGY — OIDC (Workload Identity Federation):
#   NO client secrets are stored anywhere in this code or in Azure DevOps.
#   Instead, the pipeline authenticates via short-lived OIDC tokens issued
#   by Azure DevOps and trusted by the app registration sp-terraform-devops-aks.
#
#   How it works:
#     1. Azure DevOps pipeline requests an OIDC token from Microsoft Entra ID
#     2. Entra ID validates the token against the federated credential we configured
#     3. Entra ID returns a short-lived access token for the app registration
#     4. Terraform uses that token to authenticate to Azure — no secret ever stored
#
#   Locally (your machine):
#     Run "az login" before running terraform commands.
#     Terraform will use your Azure CLI session automatically.
#
#   In Azure Pipelines:
#     The ARM_* environment variables are injected automatically by the
#     AzureCLI or AzureRM pipeline task when using the service connection
#     sc-terraform-devops-aks. You do NOT set these manually.
#
# COST: Provider configuration has no cost impact.
# =============================================================================

provider "azurerm" {
  # ---------------------------------------------------------------------------
  # use_oidc = true tells the provider to authenticate via OIDC token exchange
  # rather than a client secret. Required for Workload Identity Federation.
  # ---------------------------------------------------------------------------
  use_oidc = true

  # ---------------------------------------------------------------------------
  # features {} is required by the azurerm provider even when empty.
  # We configure specific behaviours here to prevent accidental data loss.
  # ---------------------------------------------------------------------------
  features {
    # Prevent accidental hard-deletion of Key Vault during terraform destroy.
    # Soft-deleted vaults are recoverable for the retention period (7 days here).
    # Set purge_soft_delete_on_destroy = true only if you need clean teardown
    # in a CI environment and understand the implications.
    key_vault {
      purge_soft_delete_on_destroy    = false # Keep soft-deleted vaults — safer
      recover_soft_deleted_key_vaults = true  # Auto-recover on re-create
    }

    # Prevent destroying a resource group that still contains resources.
    # This is a last-resort safety net — Terraform should manage all resources
    # inside the RG, but this catches edge cases.
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }

  # ---------------------------------------------------------------------------
  # Credentials are NOT hardcoded here. They are injected at runtime via
  # environment variables set by the Azure DevOps pipeline task:
  #
  #   ARM_CLIENT_ID       = app registration client ID
  #   ARM_TENANT_ID       = Entra ID tenant ID
  #   ARM_SUBSCRIPTION_ID = target Azure subscription ID
  #   ARM_USE_OIDC        = true (signals OIDC token exchange)
  #
  # Locally these are picked up from your "az login" session automatically.
  # ---------------------------------------------------------------------------
}

provider "random" {
  # No configuration needed — random provider runs entirely locally
}
