output "server_ipv4" {
  value = hcloud_server.main.ipv4_address
}

output "server_ipv6" {
  value = hcloud_server.main.ipv6_address
}

output "nameservers" {
  description = "Set these as the nameservers of the domain at your registrar (once)."
  value       = var.manage_dns ? hcloud_zone.main[0].authoritative_nameservers.assigned : []
}

output "urls" {
  value = {
    website = "https://${var.domain}"
    app     = "https://app.${var.domain}"
    mqtt    = "mqtt.${var.domain}:1883"
  }
}

output "ssh" {
  value = "ssh root@${hcloud_server.main.ipv4_address}"
}
