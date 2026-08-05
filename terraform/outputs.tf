# =============================================================================
# outputs.tf
# PURPOSE: Exposes useful values after "terraform apply" completes.
#
# HOW OUTPUTS ARE USED:
#   - Printed to terminal after a successful apply
#   - Read by pipeline steps: terraform output -raw <name>
#   - Referenced by other Terraform configs via remote state data source
#
# SENSITIVE VALUES:
#   Mark with sensitive = true — Terraform redacts them from terminal output
#   and plan files (shows "<sensitive>" instead of the actual value).
# =============================================================================


# -----------------------------------------------------------------------------
# RESOURCE GROUP
# -----------------------------------------------------------------------------

output "resource_group_name" {
  description = "Name of the main resource group. Use in az CLI commands to scope operations."
  value       = azurerm_resource_group.main.name
}

output "resource_group_location" {
  description = "Azure region where all resources are deployed."
  value       = azurerm_resource_group.main.location
}


# -----------------------------------------------------------------------------
# AKS
# -----------------------------------------------------------------------------

output "aks_cluster_name" {
  description = "AKS cluster name. Used in pipeline steps and kubectl configuration."
  value       = azurerm_kubernetes_cluster.main.name
}

output "aks_cluster_id" {
  description = "Full Azure resource ID of the AKS cluster."
  value       = azurerm_kubernetes_cluster.main.id
}

output "aks_get_credentials_command" {
  description = "Run this command locally to configure kubectl to connect to this cluster."
  value       = "az aks get-credentials --resource-group ${azurerm_resource_group.main.name} --name ${azurerm_kubernetes_cluster.main.name} --overwrite-existing"
  # After running this:
  #   kubectl get nodes          — verify nodes are Ready
  #   kubectl get pods -A        — see all system pods
}

output "aks_kubelet_identity_object_id" {
  description = "Object ID of the AKS kubelet managed identity. Needed for additional role assignments."
  value       = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
}


# -----------------------------------------------------------------------------
# ACR
# -----------------------------------------------------------------------------

output "acr_name" {
  description = "ACR registry name."
  value       = azurerm_container_registry.main.name
}

output "acr_login_server" {
  description = "ACR login server URL. Use as the image prefix in Dockerfiles and Helm values."
  value       = azurerm_container_registry.main.login_server
  # Example: acraksargocddev.azurecr.io
  # Image tags: acraksargocddev.azurecr.io/myapp:v1.0.0
}


# -----------------------------------------------------------------------------
# SUMMARY — single output for quick reference after apply
# -----------------------------------------------------------------------------

output "summary" {
  description = "Quick reference of all key resource names and endpoints."
  value = {
    resource_group = azurerm_resource_group.main.name
    aks_cluster    = azurerm_kubernetes_cluster.main.name
    acr_server     = azurerm_container_registry.main.login_server
    location       = azurerm_resource_group.main.location
    environment    = var.environment
    kubectl_cmd    = "az aks get-credentials --resource-group ${azurerm_resource_group.main.name} --name ${azurerm_kubernetes_cluster.main.name} --overwrite-existing"
  }
}
