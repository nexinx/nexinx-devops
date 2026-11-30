# Hands the new server to Ansible: writes ../ansible-sn/inventory/hosts.yml after every apply.
resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible-sn/inventory/hosts.yml"
  file_permission = "0644"
  content = yamlencode({
    all = {
      children = {
        nexinx = {
          hosts = {
            (var.server_name) = {
              ansible_host = hcloud_server.main.ipv4_address
              ansible_user = "root"
              domain       = var.domain
            }
          }
        }
      }
    }
  })
}
