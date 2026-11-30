# Single-node production: one Hetzner Cloud server running the whole docker compose stack
# (Caddy for HTTPS, web UI, API, worker, PostgreSQL, Mosquitto, website). Ansible does the rest.

resource "hcloud_ssh_key" "admin" {
  name       = "${var.server_name}-admin"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# Cloud firewall in front of the server. Docker publishes ports past ufw/iptables rules on the host,
# so this is the layer that actually decides what the internet can reach.
resource "hcloud_firewall" "main" {
  name = "${var.server_name}-fw"

  rule {
    description = "SSH"
    direction   = "in"
    protocol    = "tcp"
    port        = "22"
    source_ips  = var.admin_cidrs
  }

  rule {
    description = "HTTP (Let's Encrypt + redirect to HTTPS)"
    direction   = "in"
    protocol    = "tcp"
    port        = "80"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  rule {
    description = "HTTPS"
    direction   = "in"
    protocol    = "tcp"
    port        = "443"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  rule {
    description = "HTTP/3"
    direction   = "in"
    protocol    = "udp"
    port        = "443"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  rule {
    description = "MQTT for the base stations"
    direction   = "in"
    protocol    = "tcp"
    port        = "1883"
    source_ips  = var.mqtt_cidrs
  }

  rule {
    description = "Ping"
    direction   = "in"
    protocol    = "icmp"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }
}

resource "hcloud_server" "main" {
  name         = var.server_name
  server_type  = var.server_type
  image        = var.image
  location     = var.location
  ssh_keys     = [hcloud_ssh_key.admin.id]
  firewall_ids = [hcloud_firewall.main.id]
  backups      = var.enable_backups

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  labels = {
    app  = "nexinx"
    role = "single-node"
  }

  lifecycle {
    # The server holds the database. Destroying it must be a deliberate edit of this file.
    prevent_destroy = true
    # Changing these would rebuild the server; the OS is maintained by Ansible instead.
    ignore_changes = [image, ssh_keys]
  }
}
