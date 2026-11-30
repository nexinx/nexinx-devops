# DNS for nexinx.de in Hetzner DNS (managed through the Cloud API).
# After the first apply, set the domain's nameservers at your registrar to the ones in the
# `nameservers` output. Until then the records exist but nobody asks Hetzner for them.

locals {
  # nexinx.de = website, www = redirect, app = platform, mqtt = base stations
  hosts = toset(["@", "www", "app", "mqtt"])

  extra_records = { for r in var.extra_records : "${r.name}/${r.type}" => r }
}

resource "hcloud_zone" "main" {
  count = var.manage_dns ? 1 : 0

  name = var.domain
  mode = "primary"
  ttl  = 3600
}

resource "hcloud_zone_rrset" "a" {
  for_each = var.manage_dns ? local.hosts : toset([])

  zone    = hcloud_zone.main[0].name
  name    = each.key
  type    = "A"
  ttl     = 300
  records = [{ value = hcloud_server.main.ipv4_address }]
}

resource "hcloud_zone_rrset" "aaaa" {
  for_each = var.manage_dns ? local.hosts : toset([])

  zone    = hcloud_zone.main[0].name
  name    = each.key
  type    = "AAAA"
  ttl     = 300
  records = [{ value = hcloud_server.main.ipv6_address }]
}

# Only Let's Encrypt may issue certificates for the domain.
resource "hcloud_zone_rrset" "caa" {
  count = var.manage_dns ? 1 : 0

  zone    = hcloud_zone.main[0].name
  name    = "@"
  type    = "CAA"
  ttl     = 3600
  records = [{ value = "0 issue \"letsencrypt.org\"" }]
}

resource "hcloud_zone_rrset" "extra" {
  for_each = var.manage_dns ? local.extra_records : {}

  zone    = hcloud_zone.main[0].name
  name    = each.value.name
  type    = each.value.type
  ttl     = each.value.ttl
  records = [for v in each.value.values : { value = v }]
}
