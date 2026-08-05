# =============================================================================
# variables.tf
# PURPOSE: Declares all input variables for this project.
#
# HOW VARIABLES WORK:
#   - Declare the variable here (name, type, description, default, validation)
#   - Reference it elsewhere with: var.variable_name
#   - Set actual values in terraform.tfvars (not committed) or
#     terraform.tfvars.example (committed — no secrets, safe for Git)
#
# NEVER put real secrets, passwords, or keys in this file or tfvars.
# Secrets come from Key Vault at pipeline runtime.
# =============================================================================


# -----------------------------------------------------------------------------
# GENERAL
# -----------------------------------------------------------------------------

variable "project" {
  description = "Short project identifier used in all resource names. Lowercase, no spaces."
  type        = string
  default     = "aksargocd"

  validation {
    condition     = can(regex("^[a-z0-9]{3,12}$", var.project))
    error_message = "Project must be 3-12 lowercase alphanumeric characters only (no hyphens — some Azure resources disallow them)."
  }
}

variable "environment" {
  description = "Deployment environment. Controls naming and resource sizing."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "location" {
  description = "Azure region for all resources. Use 'eastus' to match the existing state storage account region."
  type        = string
  default     = "eastus"
}

variable "tags" {
  description = "Tags applied to every resource. Use these to track costs in Azure Cost Management."
  type        = map(string)
  default = {
    ManagedBy   = "Terraform"
    Project     = "devops-aks-argocd"
    Environment = "dev"
    Owner       = "fabian"
    Repo        = "dev.azure.com/nufaze84/devops-aks-argocd"
  }
}


# -----------------------------------------------------------------------------
# NETWORKING
# COST: VNets and subnets are free in Azure.
# -----------------------------------------------------------------------------

variable "vnet_address_space" {
  description = "CIDR block for the Virtual Network. Must not overlap with other VNets if peering is planned."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_address_space, 0))
    error_message = "vnet_address_space must be a valid CIDR block."
  }
}

variable "aks_subnet_cidr" {
  description = "CIDR for the AKS node subnet. Must fall within vnet_address_space."
  type        = string
  default     = "10.0.1.0/24"

  validation {
    condition     = can(cidrhost(var.aks_subnet_cidr, 0))
    error_message = "aks_subnet_cidr must be a valid CIDR block."
  }
}


# -----------------------------------------------------------------------------
# AKS CLUSTER
#
# COST BREAKDOWN (dev defaults):
#   Control plane : FREE — Azure absorbs this cost
#   Node pool     : 1x Standard_B2s = ~$30-35/month while running
#
# ⚠️  IMPORTANT: Run "terraform destroy" at the end of every session.
#     The node pool is the only significant cost in this project.
#     Treat every session as: spin up → learn → tear down.
# -----------------------------------------------------------------------------

variable "aks_node_count" {
  description = "Number of nodes in the default node pool. Use 1 for dev to minimise cost."
  type        = number
  default     = 1

  validation {
    condition     = var.aks_node_count >= 1 && var.aks_node_count <= 5
    error_message = "Node count must be between 1 and 5 for this project."
  }
}

variable "aks_node_vm_size" {
  description = "VM size for AKS nodes. Standard_B2s is the cheapest size that comfortably runs AKS + Argo CD."
  type        = string
  default     = "Standard_B2s"
  # Cost reference:
  #   Standard_B2s    = ~$30/month  ← use this for dev/learning
  #   Standard_D2s_v3 = ~$70/month  ← use for staging/prod
}

variable "aks_kubernetes_version" {
  description = "Kubernetes version for the AKS cluster. Pin to a specific minor version — auto-upgrades can break things."
  type        = string
  default     = "1.30"
}


# -----------------------------------------------------------------------------
# ACR — AZURE CONTAINER REGISTRY
#
# COST:
#   Basic tier = ~$5/month flat + $0.003/GB storage
#   Only create ACR if we end up pushing custom container images.
#   For a pure GitOps/manifest project using public images, ACR is optional.
# -----------------------------------------------------------------------------

variable "acr_sku" {
  description = "ACR pricing tier. Basic is sufficient for a personal/dev project."
  type        = string
  default     = "Basic"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.acr_sku)
    error_message = "ACR SKU must be Basic, Standard, or Premium."
  }
}
