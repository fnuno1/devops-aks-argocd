# devops-aks-argocd — Living Session Notes

> **Living document** — updated at the end of every session.  
> Purpose: capture decisions, commands run, errors hit, and what's next so any
> session can pick up exactly where the last one left off.

---

## Project Overview

**Goal:** Build a portfolio project that mirrors the LCPTracker production stack (AKS + Argo CD) to close Kubernetes and IaC skill gaps before starting as DevOps Engineer I on **August 17, 2026**.

**Stack:**
- **IaC:** Terraform (remote state in Azure Blob Storage, OIDC auth — no secrets)
- **CI:** Azure Pipelines
- **CD:** Argo CD (GitOps — cluster pulls from this repo)
- **Cluster:** Azure Kubernetes Service (AKS)
- **Registry:** Azure Container Registry (ACR, Basic tier)
- **Auth everywhere:** OIDC / Workload Identity Federation — never client secrets

**Repo:** `dev.azure.com/nufaze84/devops-aks-argocd`  
**Local path:** `D:\devops-aks-argocd\`

---

## Governing Rules (non-negotiable, every session)

| Rule | Detail |
|------|--------|
| **Always state where commands run** | Use 📁 LOCAL TERMINAL, 📋 Azure Pipelines, ☸️ kubectl, etc. |
| **All code must have thorough inline comments** | No exceptions |
| **Explain Azure costs before creating any resource** | AKS node ~$30-35/month, ACR Basic ~$5/month |
| **Never reference AppData folder paths to the user** | Use "my working folder" or file cards only |
| **OIDC / Workload Identity Federation** | Never client secrets |
| **Remote backend in Azure Storage** | Never local state |
| **LF line endings via .gitattributes** | Committed FIRST before any other file |
| **terraform destroy at end of every session** | Once AKS exists — ~$30-35/month while running |

---

## Azure Resources

### Terraform State Storage (permanent — never destroy)
| Resource | Value |
|----------|-------|
| Resource Group | `RG-Terraform-State` |
| Storage Account | `sttfstatedevfn001` |
| Container | `tfstate` |
| State key | `dev/terraform.tfstate` |
| Auth | Entra ID (no shared keys — `use_azuread_auth = true`) |

### Project Resources (destroyed each session — recreated with `terraform apply`)
| Resource | Name |
|----------|------|
| Resource Group | `rg-aksargocd-dev` |
| VNet | `vnet-aksargocd-dev` |
| Subnet | `snet-aks-aksargocd-dev` |
| NSG | `nsg-aks-aksargocd-dev` |
| ACR | `acraksargocddev` |
| AKS cluster | `aks-aksargocd-dev` |

### Azure DevOps
| Item | Value |
|------|-------|
| Org | `dev.azure.com/nufaze84` |
| Project | `devops-aks-argocd` |
| Service connection | `sc-azure-oidc-dev` (Workload Identity Federation) |

### Entra ID
| Item | Value |
|------|-------|
| App registration | Used for Azure DevOps service connection |
| Federated credential issuer | `https://login.microsoftonline.com/<tenant-id>/v2.0` |
| Personal account object ID | `69ae31cb-f902-449d-8dd0-b6caceb1efcc` |

---

## Terraform File Structure

```
terraform/
├── versions.tf          # Required Terraform and provider versions
├── providers.tf         # azurerm (use_oidc = true) + random providers
├── backend.tf           # Remote state: Azure Blob Storage, Entra ID auth
├── variables.tf         # All input variables with types, descriptions, validations
├── locals.tf            # Computed values (name_prefix, common_tags, acr_name, etc.)
├── main.tf              # All Azure resources (RG, VNet, NSG, ACR, AKS, role assignment)
├── outputs.tf           # Useful values after apply (cluster name, ACR server, etc.)
├── terraform.tfvars.example  # Safe to commit — no secrets
└── .terraform.lock.hcl # Committed — locks provider versions
```

**Terraform version:** `>= 1.9, < 2.0`  
**azurerm version:** `~> 4.0` (locked to 4.81.0)  
**random version:** `~> 3.6` (locked to 3.9.0)

---

## Key Terraform Decisions

### Why `use_azuread_auth = true` on the backend
The storage account has shared key access **disabled** (security hardening). Terraform must authenticate with Entra ID (RBAC) instead. The pipeline service principal and your personal account both need `Storage Blob Data Contributor` on the storage account.

### Why `tenant_id` is in the AAD RBAC block
```hcl
azure_active_directory_role_based_access_control {
  azure_rbac_enabled = true
  # tenant_id was added to fix: "Missing required argument"
}
```
The azurerm provider v4 requires either `tenant_id` or `admin_group_object_ids` in this block. We use `data.azurerm_client_config.current.tenant_id` to avoid hardcoding it.

### Why `prevent_destroy = true` on ACR
Destroying ACR deletes all images. If pods are running that reference those image tags, they'll crash with `ImagePullBackOff`. The safeguard forces a conscious decision before deletion.

### AcrPull role assignment
```hcl
resource "azurerm_role_assignment" "aks_acr_pull" {
  principal_id         = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
  role_definition_name = "AcrPull"
  scope                = azurerm_container_registry.main.id
  skip_service_principal_aad_check = true
}
```
Without this, every pod deployment fails with `ImagePullBackOff`.

---

## Session 1 — Previous Laptop (from handoff)

### What was done
- Chose project: `devops-aks-argocd` (mirrors LCPTracker's AKS + Argo CD stack)
- Set up Azure DevOps project (Agile process)
- Created Entra ID app registration for service connection
- Set up Workload Identity Federation federated credential
- Created Azure DevOps service connection `sc-azure-oidc-dev`
- Created Terraform state storage: `RG-Terraform-State` / `sttfstatedevfn001`
- Wrote all Terraform files (versions, providers, backend, variables, locals, main, outputs)
- Ran `terraform init` — succeeded with remote state
- Ran `terraform plan` — clean, 8 resources to add

### Errors hit and fixed
| Error | Root Cause | Fix |
|-------|-----------|-----|
| `terraform init` 403 | Storage account had shared key disabled | Assigned `Storage Blob Data Contributor` to personal account object ID on `sttfstatedevfn001` |
| `az role assignment --assignee` failed | Gmail address not valid as assignee | Used `--assignee-object-id` with object ID from `az ad signed-in-user show` |
| AKS AAD RBAC block: Missing required argument | azurerm v4 needs `tenant_id` or `admin_group_object_ids` | Added `tenant_id = data.azurerm_client_config.current.tenant_id` |
| OIDC error `AADSTS700211` | Federated credential issuer was wrong (`vstoken.dev.azure.com/...`) | Updated issuer to `https://login.microsoftonline.com/<tenant-id>/v2.0` |
| Federated credential subject mismatch | Manual `sc://` format didn't match what Azure DevOps auto-generates | Copied auto-generated subject from the service connection and updated the credential |
| `git push` failed — branch not found | Local branch was named `master` | `git branch -m master main` |
| `.terraform.lock.hcl` ignored by Git | It was listed in `.gitignore` | Removed it — only `.terraform/` directory should be ignored |
| Terraform not found after install | PATH not updated until shell restart | Closed and reopened PowerShell |
| Repo created in `C:\Windows\System32` | Ran `git init` from wrong directory | Deleted, moved to `D:\devops-aks-argocd\` |

---

## Session 3 — Personal Laptop (2026-08-07)

### What was done
- Picked up from handoff — all Terraform files in place, plan clean at 8 resources
- Confirmed Azure connector is connected to personal tenant
- Decided to use **Bash** (not PowerShell) for consistency with Linux pipelines
- Created `.gitattributes` (LF enforcement) and `.gitignore`
- Confirmed `terraform plan` still clean after moving to new machine
- Resolved OIDC federated credential issues (see errors above from Session 1)
- Confirmed `git push` to `main` succeeded
- Created `docs/` folder in repo
- Installed `azure-devops-coach` skill
- Added `git-fundamentals.html` study tool to `docs/`
- Added `session-notes.md` living document to `docs/`

### Errors hit in this session
| Error | Root Cause | Fix |
|-------|-----------|-----|
| Copy-Item for session notes failed | Path complexity; AppData path too deep | Connected folder via Cowork file connector instead |

### Terraform plan output (confirmed clean)
```
Plan: 8 to add, 0 to change, 0 to destroy.

Resources:
  + azurerm_container_registry.main
  + azurerm_kubernetes_cluster.main
  + azurerm_network_security_group.aks
  + azurerm_resource_group.main
  + azurerm_role_assignment.aks_acr_pull
  + azurerm_subnet.aks
  + azurerm_subnet_network_security_group_association.aks
  + azurerm_virtual_network.main
```

---

## Session 4 — Personal Laptop (2026-08-08)

### What was done
- Ran `terraform apply` — all 8 resources created successfully
- Hit k8s version errors (1.30 and 1.31 no longer supported in eastus)
- Updated `aks_kubernetes_version` to `1.36` (latest stable in eastus)
- AKS cluster `aks-aksargocd-dev` created successfully (k8s v1.36.2)
- ACR `acraksargocddev` login server: `acraksargocddev.azurecr.io`
- Ran `az aks get-credentials` — kubeconfig merged
- Installed `kubelogin` via `az aks install-cli`
- Ran `kubelogin convert-kubeconfig -l azurecli` to use az CLI auth
- Assigned `Azure Kubernetes Service RBAC Cluster Admin` to personal account on cluster
- Verified node is `Ready`: `aks-system-75737932-vmss000000`
- Started Argo CD install via Helm (in progress)

### Errors hit in this session
| Error | Root Cause | Fix |
|-------|-----------|-----|
| `K8sVersionNotSupported` for 1.30 | 1.30 reached end of life in eastus | Changed to 1.31 |
| `K8sVersionNotSupported` for 1.31 | 1.31 is LTS-only, requires opt-in | Changed to 1.36 |
| `kubelogin not found` after install | PATH not updated until new shell | Opened new PowerShell window |
| `nodes is forbidden` | Personal account had no AKS RBAC role | Assigned `Azure Kubernetes Service RBAC Cluster Admin` via az CLI |

### Key outputs from terraform apply
| Output | Value |
|--------|-------|
| AKS cluster name | `aks-aksargocd-dev` |
| AKS cluster k8s version | `1.36.2` |
| ACR login server | `acraksargocddev.azurecr.io` |
| Kubelet identity object ID | `a69192b6-7ce1-4e8e-bd09-297c8ae87a61` |
| Resource group | `rg-aksargocd-dev` |

### Role assignment added (manual — not in Terraform)
```bash
# Personal account → AKS RBAC Cluster Admin
az role assignment create \
  --assignee-object-id 69ae31cb-f902-449d-8dd0-b6caceb1efcc \
  --assignee-principal-type User \
  --role "Azure Kubernetes Service RBAC Cluster Admin" \
  --scope "/subscriptions/4423293e-b6ac-4326-acd5-7c11b698b384/resourceGroups/rg-aksargocd-dev/providers/Microsoft.ContainerService/managedClusters/aks-aksargocd-dev"
```
> ⚠️ This role assignment is NOT in Terraform state. You will need to re-run this command after every `terraform apply` that recreates the AKS cluster.

---

## Commands Reference

### Start of every session — spin up infrastructure

```bash
# 📁 LOCAL TERMINAL — D:\devops-aks-argocd\terraform

# Login first
az login

# Apply infrastructure (~5-10 min for AKS)
# ⚠️ Cost: ~$30-35/month while running — destroy at end of session
terraform apply -var-file="terraform.tfvars"
```

### Get kubectl credentials after apply

```bash
# 📁 LOCAL TERMINAL
az aks get-credentials \
  --resource-group rg-aksargocd-dev \
  --name aks-aksargocd-dev \
  --overwrite-existing

# Verify cluster is healthy
kubectl get nodes
kubectl get pods -A
```

### End of every session — destroy infrastructure

```bash
# 📁 LOCAL TERMINAL — D:\devops-aks-argocd\terraform
# ⚠️ Do this EVERY session to avoid ~$30-35/month charge

# First, temporarily remove prevent_destroy from ACR if destroying everything
terraform destroy -var-file="terraform.tfvars"
```

> **Note:** `prevent_destroy = true` on the ACR will block a full destroy.  
> Remove it temporarily if you want to tear down everything, then restore it.

### Useful az CLI commands

```bash
# 📁 LOCAL TERMINAL

# Check current login and tenant
az account show

# Check role assignments on state storage
az role assignment list \
  --scope "/subscriptions/<sub-id>/resourceGroups/RG-Terraform-State/providers/Microsoft.Storage/storageAccounts/sttfstatedevfn001" \
  --output table

# Check AKS cluster status
az aks show \
  --resource-group rg-aksargocd-dev \
  --name aks-aksargocd-dev \
  --query "{state:provisioningState, k8sVersion:kubernetesVersion}" \
  --output table
```

---

## What's Next (Pending Tasks)

### Immediate — next session
- [ ] Re-assign `Azure Kubernetes Service RBAC Cluster Admin` role after every apply (not in Terraform state)
- [ ] Run `az aks get-credentials` + `kubelogin convert-kubeconfig -l azurecli` to reconnect kubectl
- [ ] `kubectl get nodes` — verify node is Ready
- [ ] `kubectl get pods -A` — verify system pods are healthy

### Argo CD — COMPLETED this session ✅
- [x] Installed Argo CD via Helm into `argocd` namespace
- [x] All 7 Argo CD pods Running
- [x] Accessed UI via port-forward: `kubectl port-forward svc/argocd-server -n argocd 8080:443`
- [x] Got admin password (PowerShell base64 decode — see commands below)
- [x] Connected Azure DevOps repo via HTTPS + PAT
- [x] Created `nginx-demo` Application (Automatic sync, Prune, Self Heal)
- [x] Pushed manifests to `apps/nginx/` — Argo CD synced automatically
- [x] 2 nginx pods Running in `nginx-demo` namespace
- [x] Verified nginx via port-forward: `kubectl port-forward svc/nginx-demo -n nginx-demo 8081:80`
- [x] Full GitOps loop confirmed: Git push → Argo CD sync → pods running

### Next session
- [ ] Wire Argo CD to watch a real app (not just nginx demo)
- [ ] Add Helm chart support to Argo CD app
- [ ] Build Azure Pipelines CI pipeline (Validate → Plan → Approve → Apply)
- [ ] Add `aks_admin_object_id` to `terraform.tfvars` so role assignment is automated

### Azure Pipelines (CI)
- [ ] Write `azure-pipelines.yml` with stages:
  1. **Validate** — `terraform fmt -check`, `terraform validate`
  2. **Plan** — `terraform plan`, publish plan artifact
  3. **Approve** — manual approval gate before prod
  4. **Apply** — `terraform apply` with saved plan

### Resume value
This project demonstrates:
- Terraform IaC with remote state and OIDC (no secrets anywhere)
- AKS provisioning with managed identity and RBAC
- GitOps with Argo CD
- Azure Pipelines CI with gated deployments
- The exact stack LCPTracker runs in production

---

## File Checklist (committed to repo)

```
D:\devops-aks-argocd\
├── .gitattributes              ✅ committed first (LF enforcement)
├── .gitignore                  ✅ committed
├── docs/
│   └── session-notes.md        ✅ this file
└── terraform/
    ├── .terraform.lock.hcl     ✅ committed (locks provider versions)
    ├── versions.tf             ✅
    ├── providers.tf            ✅
    ├── backend.tf              ✅
    ├── variables.tf            ✅
    ├── locals.tf               ✅
    ├── main.tf                 ✅
    ├── outputs.tf              ✅
    └── terraform.tfvars.example ✅ (safe — no secrets)
```

Files NOT committed (excluded by .gitignore):
- `terraform/terraform.tfvars` — your actual variable values
- `terraform/.terraform/` — provider binaries (re-downloaded by `terraform init`)
- `*.tfplan`, `*.tfstate` — plan and state files
