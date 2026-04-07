# ---- General ----

variable "prefix" {
  description = "Prefix for all resource names"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "subscription_id" {
  description = "Azure subscription ID"
  type        = string
}

# ---- Network ----

variable "vnet_address_space" {
  description = "Address space for the virtual network"
  type        = list(string)
  default     = ["10.10.0.0/16"]
}

variable "subnet_address_prefix" {
  description = "Address prefix for the subnet"
  type        = string
  default     = "10.10.1.0/24"
}

# ---- VMSS ----

variable "vmss_sku" {
  description = "VM size/SKU for VMSS instances"
  type        = string
  default     = "Standard_D4s_v3"
}

variable "vmss_instance_count" {
  description = "Number of VMSS instances (TFE nodes)"
  type        = number
  default     = 2
}

variable "os_disk_size_gb" {
  description = "OS disk size in GB for VMSS instances"
  type        = number
  default     = 30
}

variable "admin_username" {
  description = "Admin username for VMSS instances"
  type        = string
}

variable "ssh_public_key" {
  description = "SSH public key for VMSS instance access"
  type        = string
}

# ---- SSH Debug NAT Pool ----

variable "ssh_nat_port_start" {
  description = "Start of frontend port range for SSH debug NAT pool"
  type        = number
  default     = 2222
}

variable "ssh_nat_port_end" {
  description = "End of frontend port range for SSH debug NAT pool"
  type        = number
  default     = 2230
}

# ---- Redis ----

variable "redis_sku" {
  description = "Azure Managed Redis SKU (e.g. Balanced_B1, Balanced_B3, ComputeOptimized_X3)"
  type        = string
  default     = "Balanced_B1"
}

# ---- PostgreSQL ----

variable "db_version" {
  description = "PostgreSQL version"
  type        = string
  default     = "16"
}

variable "db_admin_username" {
  description = "PostgreSQL administrator login"
  type        = string
  default     = "tfeadmin"
}

variable "db_storage_mb" {
  description = "PostgreSQL storage in MB"
  type        = number
  default     = 32768
}

variable "db_sku" {
  description = "PostgreSQL SKU name"
  type        = string
  default     = "GP_Standard_D2s_v3"
}

variable "tfe_database_password" {
  description = "TFE database password"
  type        = string
  sensitive   = true
}

variable "tfe_db_name" {
  description = "TFE database name"
  type        = string
  default     = "tfedb"
}

# ---- Storage ----

variable "storage_account_tier" {
  description = "Storage account tier"
  type        = string
  default     = "Standard"
}

variable "storage_replication_type" {
  description = "Storage account replication type"
  type        = string
  default     = "LRS"
}

variable "blob_container_name" {
  description = "Blob storage container name"
  type        = string
}

# ---- DNS / ACME ----

variable "aws_region" {
  description = "AWS region for Route53"
  type        = string
}

variable "hosted_zone_name" {
  description = "Route53 hosted zone name"
  type        = string
}

variable "dns_record" {
  description = "DNS record FQDN for TFE"
  type        = string
}

variable "dns_ttl" {
  description = "TTL for Route53 DNS record in seconds"
  type        = number
  default     = 60
}

variable "acme_server_url" {
  description = "ACME server URL (Let's Encrypt production or staging)"
  type        = string
}

variable "acme_min_days_remaining" {
  description = "Minimum days remaining before ACME certificate renewal"
  type        = number
  default     = 30
}

variable "email" {
  description = "Email address for ACME registration and TFE admin"
  type        = string
}

# ---- TFE ----

variable "tfe_image_tag" {
  description = "TFE Docker image tag"
  type        = string
}

variable "tfe_license" {
  description = "TFE license key"
  type        = string
  sensitive   = true
}

variable "tfe_encryption_password" {
  description = "TFE encryption password"
  type        = string
  sensitive   = true
}

variable "tfe_admin_password" {
  description = "TFE initial admin user password"
  type        = string
  sensitive   = true
}

variable "certs_dir" {
  description = "TFE certificates directory on the instance"
  type        = string
  default     = "/etc/terraform-enterprise/certs"
}

variable "data_dir" {
  description = "TFE data directory on the instance"
  type        = string
  default     = "/opt/terraform-enterprise/data"
}
