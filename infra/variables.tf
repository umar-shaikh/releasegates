variable "location" {
  description = "Azure region for the ephemeral ReleaseGates cluster."
  type        = string
  default     = "centralindia"
}

variable "resource_group_name" {
  description = "Deterministic workload resource group name for cleanup verification."
  type        = string
  default     = "rg-releasegates-demo"
}

variable "node_resource_group_name" {
  description = "Deterministic AKS node resource group name."
  type        = string
  default     = "rg-releasegates-demo-nodes"
}

variable "aks_cluster_name" {
  description = "AKS cluster name."
  type        = string
  default     = "aks-releasegates-demo"
}

variable "aks_dns_prefix" {
  description = "DNS prefix for the AKS API server."
  type        = string
  default     = "releasegates-demo"
}

variable "kubernetes_version" {
  description = "Optional AKS Kubernetes version; null lets Azure choose its default."
  type        = string
  default     = null
}

variable "node_count" {
  description = "Fixed worker node count for the node-drain demo."
  type        = number
  default     = 2

  validation {
    condition     = var.node_count == 2
    error_message = "ReleaseGates is intentionally sized for exactly two worker nodes."
  }
}

variable "node_vm_size" {
  description = "Small AKS node VM size. Confirm availability and pricing in the target region."
  type        = string
  default     = "Standard_D2as_v5"
}

variable "os_disk_size_gb" {
  description = "Small managed OS disk per node."
  type        = number
  default     = 32

  validation {
    condition     = var.os_disk_size_gb >= 30 && var.os_disk_size_gb <= 64
    error_message = "Keep the ephemeral demo node OS disk between 30 and 64 GB."
  }
}

variable "budget_contact_email" {
  description = "Email for the ephemeral resource-group budget alert. Leave empty to skip the budget."
  type        = string
  default     = ""
}

variable "budget_amount" {
  description = "Budget amount in the subscription billing currency; alerts are not hard caps."
  type        = number
  default     = 5
}
