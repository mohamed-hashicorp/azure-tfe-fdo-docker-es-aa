terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "4.57.0"
    }

    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }

    acme = {
      source  = "vancluever/acme"
      version = "~> 2.0"
    }

    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }

  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
  subscription_id = var.subscription_id
}

provider "aws" {
  region = var.aws_region
}

provider "acme" {
  server_url = var.acme_server_url
}

resource "azurerm_resource_group" "rg" {
  name     = "${var.prefix}-rg"
  location = var.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "${var.prefix}-vnet"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = var.vnet_address_space
}

resource "azurerm_subnet" "subnet" {
  name                 = "${var.prefix}-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnet_address_prefix]
}

# Public IP for the Load Balancer — inbound traffic, used for Route53 and ACME
resource "azurerm_public_ip" "pip" {
  name                = "${var.prefix}-pip"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

# Public IP for the NAT Gateway — outbound traffic from VMSS instances
resource "azurerm_public_ip" "nat_pip" {
  name                = "${var.prefix}-nat-pip"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_nat_gateway" "nat_gw" {
  name                = "${var.prefix}-nat-gw"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  sku_name            = "Standard"
}

resource "azurerm_nat_gateway_public_ip_association" "nat_pip_assoc" {
  nat_gateway_id       = azurerm_nat_gateway.nat_gw.id
  public_ip_address_id = azurerm_public_ip.nat_pip.id
}

resource "azurerm_subnet_nat_gateway_association" "subnet_nat" {
  subnet_id      = azurerm_subnet.subnet.id
  nat_gateway_id = azurerm_nat_gateway.nat_gw.id
}

resource "azurerm_network_security_group" "nsg" {
  name                = "${var.prefix}-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "SSH"
    priority                   = 1001
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "HTTPS"
    priority                   = 1002
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "HTTP"
    priority                   = 1003
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "80"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  # Vault cluster communication between VMSS nodes (active-active)
  security_rule {
    name                       = "VaultCluster"
    priority                   = 1004
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "8201"
    source_address_prefix      = var.subnet_address_prefix
    destination_address_prefix = "*"
  }

}

resource "azurerm_subnet_network_security_group_association" "subnet_nsg" {
  subnet_id                 = azurerm_subnet.subnet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

# --- Load Balancer ---
resource "azurerm_lb" "tfe_lb" {
  name                = "${var.prefix}-lb"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "frontend"
    public_ip_address_id = azurerm_public_ip.pip.id
  }
}

resource "azurerm_lb_backend_address_pool" "tfe_lb_backend" {
  loadbalancer_id = azurerm_lb.tfe_lb.id
  name            = "tfe-backend-pool"
}

resource "azurerm_lb_probe" "tfe_lb_probe" {
  loadbalancer_id = azurerm_lb.tfe_lb.id
  name            = "https-probe"
  port            = 443
  protocol        = "Tcp"
}

resource "azurerm_lb_rule" "tfe_lb_https" {
  loadbalancer_id                = azurerm_lb.tfe_lb.id
  name                           = "https"
  protocol                       = "Tcp"
  frontend_port                  = 443
  backend_port                   = 443
  frontend_ip_configuration_name = "frontend"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.tfe_lb_backend.id]
  probe_id                       = azurerm_lb_probe.tfe_lb_probe.id
}

resource "azurerm_lb_rule" "tfe_lb_http" {
  loadbalancer_id                = azurerm_lb.tfe_lb.id
  name                           = "http"
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "frontend"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.tfe_lb_backend.id]
  probe_id                       = azurerm_lb_probe.tfe_lb_probe.id
}

# Temporary NAT pool for SSH debugging — remove after done
resource "azurerm_lb_nat_pool" "ssh_debug" {
  resource_group_name            = azurerm_resource_group.rg.name
  loadbalancer_id                = azurerm_lb.tfe_lb.id
  name                           = "ssh-debug"
  protocol                       = "Tcp"
  frontend_port_start            = var.ssh_nat_port_start
  frontend_port_end              = var.ssh_nat_port_end
  backend_port                   = 22
  frontend_ip_configuration_name = "frontend"
}

# --- Azure Managed Redis (required for active-active mode) ---
resource "azurerm_managed_redis" "tfe_redis" {
  name                = "${var.prefix}-redis"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  sku_name            = var.redis_sku

  high_availability_enabled = false

  default_database {
    access_keys_authentication_enabled = true
    client_protocol                    = "Plaintext"
    clustering_policy                  = "NoCluster"
  }
}

resource "azurerm_managed_redis" "tfe_redis_sidekiq" {
  name                = "${var.prefix}-redis-sidekiq"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  sku_name            = var.redis_sku

  high_availability_enabled = false

  default_database {
    access_keys_authentication_enabled = true
    client_protocol                    = "Plaintext"
    clustering_policy                  = "NoCluster"
  }
}

# --- Virtual Machine Scale Set ---
resource "azurerm_linux_virtual_machine_scale_set" "vmss" {
  name                = "${var.prefix}-vmss"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = var.vmss_sku
  instances           = var.vmss_instance_count

  admin_username                  = var.admin_username
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  user_data = base64encode(templatefile("${path.module}/cloud-init.tftpl", {
    admin_user              = var.admin_username
    server_cert             = indent(6, acme_certificate.server.certificate_pem)
    private_key             = indent(6, acme_certificate.server.private_key_pem)
    bundle_certs            = indent(6, acme_certificate.server.issuer_pem)
    email                   = var.email
    tfe_license             = var.tfe_license
    tfe_hostname            = var.dns_record
    tfe_admin_password      = var.tfe_admin_password
    tfe_encryption_password = var.tfe_encryption_password
    tfe_image_tag           = var.tfe_image_tag
    certs_dir               = var.certs_dir
    data_dir                = var.data_dir

    tfe_db_user     = azurerm_postgresql_flexible_server.tfe_db.administrator_login
    tfe_db_password = var.tfe_database_password
    tfe_db_host     = azurerm_postgresql_flexible_server.tfe_db.fqdn
    tfe_db_name     = var.tfe_db_name

    tfe_azure_account_name = azurerm_storage_account.tfe_storage.name
    tfe_azure_container    = azurerm_storage_container.tfe_container.name
    tfe_azure_account_key  = azurerm_storage_account.tfe_storage.primary_access_key

    tfe_redis_host             = azurerm_managed_redis.tfe_redis.hostname
    tfe_redis_password         = azurerm_managed_redis.tfe_redis.default_database[0].primary_access_key
    tfe_redis_sidekiq_host     = azurerm_managed_redis.tfe_redis_sidekiq.hostname
    tfe_redis_sidekiq_password = azurerm_managed_redis.tfe_redis_sidekiq.default_database[0].primary_access_key
  }))

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  network_interface {
    name                      = "${var.prefix}-vmss-nic"
    primary                   = true
    network_security_group_id = azurerm_network_security_group.nsg.id

    ip_configuration {
      name                                   = "ipconfig1"
      primary                                = true
      subnet_id                              = azurerm_subnet.subnet.id
      load_balancer_backend_address_pool_ids = [azurerm_lb_backend_address_pool.tfe_lb_backend.id]
      load_balancer_inbound_nat_rules_ids    = [azurerm_lb_nat_pool.ssh_debug.id]
    }
  }

  depends_on = [
    azurerm_subnet_nat_gateway_association.subnet_nat
  ]
}

output "load_balancer_public_ip" {
  value = azurerm_public_ip.pip.ip_address
}

# --- Route53 Hosted Zone ---
data "aws_route53_zone" "server_zone" {
  name         = var.hosted_zone_name
  private_zone = false
}

# --- Route53 A Record pointing to Load Balancer public IP ---
resource "aws_route53_record" "server" {
  zone_id = data.aws_route53_zone.server_zone.zone_id
  name    = var.dns_record
  type    = "A"
  ttl     = var.dns_ttl

  records = [azurerm_public_ip.pip.ip_address]
}

# ACME account private key (used to register with Let's Encrypt)
resource "tls_private_key" "acme_account" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# ACME registration (your Let's Encrypt account)
resource "acme_registration" "this" {
  account_key_pem = tls_private_key.acme_account.private_key_pem
  email_address   = var.email
}

# ACME certificate for your FQDN
resource "acme_certificate" "server" {
  account_key_pem    = acme_registration.this.account_key_pem
  common_name        = var.dns_record
  min_days_remaining = var.acme_min_days_remaining

  dns_challenge {
    provider = "route53"
    config = {
      AWS_HOSTED_ZONE_ID = data.aws_route53_zone.server_zone.zone_id
      AWS_REGION         = var.aws_region
    }
  }
}

# Database resource
resource "azurerm_postgresql_flexible_server" "tfe_db" {
  name                          = "${var.prefix}-tfe-db"
  resource_group_name           = azurerm_resource_group.rg.name
  location                      = azurerm_resource_group.rg.location
  version                       = var.db_version
  administrator_login           = var.db_admin_username
  administrator_password        = var.tfe_database_password
  storage_mb                    = var.db_storage_mb
  sku_name                      = var.db_sku
  public_network_access_enabled = true
}

# Allow VMSS outbound (via NAT Gateway static IP) to connect to PostgreSQL
resource "azurerm_postgresql_flexible_server_firewall_rule" "allow_vm" {
  name             = "allow-tfe-vmss"
  server_id        = azurerm_postgresql_flexible_server.tfe_db.id
  start_ip_address = azurerm_public_ip.nat_pip.ip_address
  end_ip_address   = azurerm_public_ip.nat_pip.ip_address
}

resource "azurerm_postgresql_flexible_server_database" "tfe_db_name" {
  name      = var.tfe_db_name
  server_id = azurerm_postgresql_flexible_server.tfe_db.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

# Fix for "Failed to Initialize Plugins" as per HashiCorp Support
resource "azurerm_postgresql_flexible_server_configuration" "require_ssl" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.tfe_db.id
  value     = "off"
}

# Fix for "Failed to Initialize Plugins": Enable required extensions
resource "azurerm_postgresql_flexible_server_configuration" "extensions" {
  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.tfe_db.id
  value     = "CITEXT,HSTORE,UUID-OSSP"
}

# Blob storage
resource "azurerm_storage_account" "tfe_storage" {
  name                     = "${lower(replace(var.prefix, "-", ""))}tfestore"
  resource_group_name      = azurerm_resource_group.rg.name
  location                 = azurerm_resource_group.rg.location
  account_tier             = var.storage_account_tier
  account_replication_type = var.storage_replication_type
}

resource "azurerm_storage_container" "tfe_container" {
  name               = var.blob_container_name
  storage_account_id = azurerm_storage_account.tfe_storage.id
}
