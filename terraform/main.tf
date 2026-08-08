# =============================================================================
# main.tf
# PURPOSE: Defines all Azure resources for this project.
#
# RESOURCE BUILD ORDER (Terraform resolves this automatically via the
# dependency graph, but understanding it helps with troubleshooting):
#
#   1. Data sources        — read current Azure context (no cost, no creation)
#   2. Resource Group      — container for all managed resources
#   3. Networking          — VNet + subnet for AKS nodes
#   4. ACR                 — container registry (built before AKS needs it)
#   5. AKS                 — the Kubernetes cluster
#   6. Role Assignment     — grants AKS permission to pull from ACR
#
# COST REMINDER:
#   ⚠️  Run "terraform destroy" at the end of every session.
#   The AKS node pool (Standard_B2s) costs ~$30-35/month while running.
#   Everything else is pennies or free.
# =============================================================================


# =============================================================================
# 1. DATA SOURCES — read existing Azure context
# Data sources never create resources. They query Azure for information
# we need to reference in other resources.
# =============================================================================

data "azurerm_client_config" "current" {}
# Provides:
#   data.azurerm_client_config.current.tenant_id       — Entra ID tenant
#   data.azurerm_client_config.current.object_id       — current identity's object ID
#   data.azurerm_client_config.current.subscription_id — active subscription


# =============================================================================
# 2. RESOURCE GROUP
# A logical container for all resources in this project.
# Deleting this RG deletes everything inside it — useful for dev teardown.
# COST: Resource groups are free.
# =============================================================================

resource "azurerm_resource_group" "main" {
  name     = "rg-${local.name_prefix}" # e.g. "rg-aksargocd-dev"
  location = var.location
  tags     = local.common_tags
}


# =============================================================================
# 3. NETWORKING
# AKS nodes run inside a dedicated subnet. We create a VNet and subnet
# rather than using defaults to maintain control over IP ranges.
# COST: VNets and subnets are free.
# =============================================================================

resource "azurerm_virtual_network" "main" {
  name                = "vnet-${local.name_prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  address_space       = [var.vnet_address_space]
  tags                = local.common_tags

  # Terraform automatically creates the RG first because we reference
  # azurerm_resource_group.main here — this is an implicit dependency.
}

resource "azurerm_subnet" "aks" {
  name                 = "snet-aks-${local.name_prefix}"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [var.aks_subnet_cidr]
}

# Network Security Group — controls inbound/outbound traffic to the AKS subnet
resource "azurerm_network_security_group" "aks" {
  name                = "nsg-aks-${local.name_prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags

  # AKS manages its own NSG rules for pod/node communication.
  # We create the NSG here so it exists in our state and can be
  # audited — additional custom rules can be added as needed.
}

# Associate the NSG with the AKS subnet
resource "azurerm_subnet_network_security_group_association" "aks" {
  subnet_id                 = azurerm_subnet.aks.id
  network_security_group_id = azurerm_network_security_group.aks.id
}


# =============================================================================
# 4. AZURE CONTAINER REGISTRY (ACR)
# Stores Docker images pushed by the CI pipeline.
# AKS pulls images from here when deploying workloads.
# COST: Basic SKU = ~$5/month flat fee + $0.003/GB storage.
# =============================================================================

resource "azurerm_container_registry" "main" {
  name                = local.acr_name # e.g. "acraksargocddev" — alphanumeric only
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = var.acr_sku   # "Basic"
  admin_enabled       = false         # Use RBAC, not admin credentials — more secure

  tags = local.common_tags

  lifecycle {
    # Prevent accidental deletion — destroying ACR loses all stored images,
    # which would break running pods that reference those image tags.
    # NOTE: To run terraform destroy at end of session, comment out prevent_destroy,
    #       destroy, then immediately restore and commit this line.
    #prevent_destroy = true
  }
}


# =============================================================================
# 5. AKS CLUSTER
# The Kubernetes cluster where Argo CD and application workloads run.
#
# COST:
#   Control plane : FREE
#   Node pool     : 1x Standard_B2s = ~$30-35/month
#   ⚠️  Destroy after every session to avoid unnecessary charges.
# =============================================================================

resource "azurerm_kubernetes_cluster" "main" {
  name                = "aks-${local.name_prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  dns_prefix          = local.aks_dns_prefix
  kubernetes_version  = var.aks_kubernetes_version
  tags                = local.common_tags

  # ---------------------------------------------------------------------------
  # DEFAULT NODE POOL
  # The group of VMs that run your workloads (pods).
  # For dev: 1 node is sufficient. Prod should use 3+ across availability zones.
  # ---------------------------------------------------------------------------
  default_node_pool {
    name           = "system"
    node_count     = var.aks_node_count   # 1 for dev
    vm_size        = var.aks_node_vm_size # Standard_B2s
    vnet_subnet_id = azurerm_subnet.aks.id

    os_disk_size_gb = 30 # Minimum disk size — keeps costs low

    node_labels = {
      "nodepool-type" = "system"
      "environment"   = var.environment
    }
  }

  # ---------------------------------------------------------------------------
  # IDENTITY
  # SystemAssigned = Azure creates and manages a Managed Identity for this
  # AKS cluster. No passwords to rotate — Azure handles token lifecycle.
  # This identity is used by AKS to manage load balancers, pull from ACR, etc.
  # ---------------------------------------------------------------------------
  identity {
    type = "SystemAssigned"
  }

  # ---------------------------------------------------------------------------
  # NETWORK PROFILE
  # kubenet: simpler networking, pods use NAT (fewer VNet IPs consumed).
  # azure CNI: pods get real VNet IPs (better for advanced networking).
  # kubenet is sufficient for this learning project.
  # ---------------------------------------------------------------------------
  network_profile {
    network_plugin = "kubenet"
    dns_service_ip = "10.0.2.10"   # Must be within service_cidr
    service_cidr   = "10.0.2.0/24" # Internal IP range for Kubernetes services
  }

  # ---------------------------------------------------------------------------
  # AZURE AD / RBAC INTEGRATION
  # Enables Azure AD for Kubernetes authentication.
  # Use "az aks get-credentials" to configure kubectl — no manual kubeconfig.
  # ---------------------------------------------------------------------------
  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  lifecycle {
    # Ignore kubernetes_version changes made outside Terraform
    # (e.g. Azure auto-patching minor versions). Prevents unintended downgrades.
    ignore_changes = [kubernetes_version]
  }
}


# =============================================================================
# 6. ROLE ASSIGNMENT — AKS → ACR
# Grants the AKS kubelet identity permission to pull images from ACR.
# Without this, every pod deployment fails with ImagePullBackOff.
# COST: Role assignments are free.
# =============================================================================

resource "azurerm_role_assignment" "aks_acr_pull" {
  principal_id = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id

  # AcrPull = read-only image pull access. Least privilege — AKS does not
  # need to push images or manage the registry.
  role_definition_name = "AcrPull"

  # Scope to the specific registry only — not the entire subscription
  scope = azurerm_container_registry.main.id

  # Speeds up role assignment for managed identities
  skip_service_principal_aad_check = true
}


# =============================================================================
# 7. ROLE ASSIGNMENT — Personal account → AKS RBAC Cluster Admin
# Grants the engineer running Terraform full kubectl access to the cluster.
#
# WHY THIS IS NEEDED:
#   The cluster uses Azure AD RBAC (azure_rbac_enabled = true), which means
#   Kubernetes RBAC is enforced via Azure role assignments — not kubeconfig.
#   Without this, kubectl commands return "Forbidden" even with valid credentials.
#
# WHY object_id NOT email:
#   Azure role assignments require an object ID, not an email address.
#   Gmail addresses are not valid assignees in Azure RBAC.
#
# COST: Role assignments are free.
# =============================================================================

resource "azurerm_role_assignment" "aks_admin" {
  principal_id = var.aks_admin_object_id

  # AKS RBAC Cluster Admin = full cluster-wide admin via Azure AD RBAC.
  # Required to run any kubectl command against an AAD-enabled AKS cluster.
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"

  # Scope to this specific cluster only — not the resource group or subscription
  scope = azurerm_kubernetes_cluster.main.id
}
