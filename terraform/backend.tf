# =============================================================================
# backend.tf
# PURPOSE: Configures remote state storage in Azure Blob Storage.
#
# WHY REMOTE STATE:
#   Terraform tracks everything it has built in a state file (terraform.tfstate).
#   Storing it remotely means:
#     - The Azure DevOps pipeline and your local machine share the same state
#     - Blob lease locking prevents two runs from corrupting state simultaneously
#     - Blob versioning (enabled on sttfstatedevfn001) gives you state history
#       and rollback capability
#
# IMPORTANT CONSTRAINTS:
#   - The backend block cannot use Terraform variables or locals.
#     All values must be hardcoded literals. This is a Terraform limitation.
#   - The storage account (sttfstatedevfn001) was created manually via the
#     bootstrap phase — it is NOT managed by this Terraform config.
#     Running terraform destroy will NOT delete the state storage account.
#
# COST: ~$0.01/month — a few KB blob in Standard LRS storage. Essentially free.
#
# AUTHENTICATION:
#   use_oidc = true and use_azuread_auth = true means Terraform authenticates
#   to the storage account via Entra ID (Azure AD) rather than storage access
#   keys. This is more secure — no shared keys to rotate or leak.
#   Locally: uses your "az login" session.
#   In pipeline: uses the OIDC service connection sc-terraform-devops-aks.
# =============================================================================

terraform {
  backend "azurerm" {
    # -------------------------------------------------------------------------
    # Resource group holding the state storage account.
    # Created manually during bootstrap — not managed by Terraform.
    # -------------------------------------------------------------------------
    resource_group_name = "RG-Terraform-State"

    # -------------------------------------------------------------------------
    # Storage account name — globally unique across all of Azure.
    # Created during bootstrap with Standard LRS, TLS 1.2, blob versioning,
    # soft delete enabled, and shared key access disabled.
    # -------------------------------------------------------------------------
    storage_account_name = "sttfstatedevfn001"

    # -------------------------------------------------------------------------
    # Blob container inside the storage account.
    # One container can hold state files for multiple projects/environments
    # by using different key values.
    # -------------------------------------------------------------------------
    container_name = "tfstate"

    # -------------------------------------------------------------------------
    # The filename for this project's state blob inside the container.
    # Path-style key keeps things organised if you add more environments later:
    #   dev/terraform.tfstate
    #   prod/terraform.tfstate
    # -------------------------------------------------------------------------
    key = "dev/terraform.tfstate"

    # -------------------------------------------------------------------------
    # Authenticate to the backend via Azure AD (Entra ID) rather than
    # storage account shared keys. Shared key access is disabled on this
    # storage account, so these flags are required.
    # -------------------------------------------------------------------------
    use_oidc        = true # Use OIDC token for authentication
    use_azuread_auth = true # Use Azure AD auth instead of storage keys
  }
}
