variable "hcloud_token" {
  description = "Hetzner Cloud API token (project > Security > API tokens, read & write). Leave empty to use HCLOUD_TOKEN."
  type        = string
  sensitive   = true
  default     = null
}

variable "domain" {
  description = "Apex domain. The website runs on it, the app on app.<domain>, base stations use mqtt.<domain>."
  type        = string
  default     = "nexinx.de"
}

variable "server_name" {
  description = "Name of the server in Hetzner Cloud."
  type        = string
  default     = "nexinx-prod"
}

variable "server_type" {
  description = "Hetzner server type. 4 vCPU / 8 GB is plenty for one shop chain. List: `hcloud server-type list`."
  type        = string
  default     = "cx33"
}

variable "location" {
  description = "Hetzner location: nbg1 (Nuremberg), fsn1 (Falkenstein), hel1 (Helsinki)."
  type        = string
  default     = "nbg1"
}

variable "image" {
  description = "Operating system image. The Ansible playbook targets Ubuntu 24.04."
  type        = string
  default     = "ubuntu-24.04"
}

variable "ssh_public_key_path" {
  description = "Your SSH public key; Ansible logs in with the matching private key."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "admin_cidrs" {
  description = "Who may reach SSH (port 22). Narrow this to your office/VPN IPs, e.g. [\"203.0.113.10/32\"]."
  type        = list(string)
  default     = ["0.0.0.0/0", "::/0"]
}

variable "mqtt_cidrs" {
  description = "Who may reach MQTT (port 1883): the public IPs of the stores whose base stations connect."
  type        = list(string)
  default     = ["0.0.0.0/0", "::/0"]
}

variable "enable_backups" {
  description = "Hetzner automatic daily server backups (7 kept, +20% of the server price)."
  type        = bool
  default     = true
}

variable "manage_dns" {
  description = "Create the DNS zone and records for var.domain in Hetzner DNS."
  type        = bool
  default     = true
}

variable "extra_records" {
  description = <<-EOT
    More DNS records for the zone, e.g. your mail provider. Moving the nameservers to Hetzner replaces the
    old DNS, so copy existing MX/TXT records here first or email to the domain stops working.
    Example: [{ name = "@", type = "MX", values = ["10 mx.example.net."] }]
  EOT
  type = list(object({
    name   = string
    type   = string
    values = list(string)
    ttl    = optional(number, 3600)
  }))
  default = []
}
