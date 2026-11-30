terraform {
  required_version = ">= 1.6"

  required_providers {
    # Hetzner Cloud: server, firewall, SSH key and (since the DNS move into the Cloud API) DNS zones.
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.54"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

# The token comes from var.hcloud_token (terraform.tfvars) or the HCLOUD_TOKEN environment variable.
provider "hcloud" {
  token = var.hcloud_token
}
