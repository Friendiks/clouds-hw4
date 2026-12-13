terraform {
  required_version = ">= 1.3.0"
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.130.0"
    }
  }
}

provider "yandex" {
  zone = var.zone
}

variable "zone" {
  type    = string
  default = "ru-central1-a"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "admin_cidr" {
  description = "Public IPv4 of your computer, with /32"
  type        = string
  validation {
    condition     = can(cidrnetmask(var.admin_cidr)) && endswith(var.admin_cidr, "/32")
    error_message = "Provide a single IPv4 address with /32."
  }
}

locals {
  subnet_cidr = "10.10.0.0/24"
  backends    = { vm-1 = "10.10.0.10", vm-2 = "10.10.0.11" }
}

data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts"
}

resource "yandex_vpc_network" "hw" {
  name = "hw4-network"
}

resource "yandex_vpc_subnet" "hw" {
  name           = "hw4-subnet"
  zone           = var.zone
  network_id     = yandex_vpc_network.hw.id
  v4_cidr_blocks = [local.subnet_cidr]
}

resource "yandex_vpc_security_group" "alb" {
  name       = "hw4-alb-sg"
  network_id = yandex_vpc_network.hw.id

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    protocol          = "TCP"
    port              = 30080
    predefined_target = "loadbalancer_healthchecks"
  }
  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_vpc_security_group" "test" {
  name       = "hw4-test-sg"
  network_id = yandex_vpc_network.hw.id

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [var.admin_cidr]
  }
  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_vpc_security_group" "backend" {
  name       = "hw4-backend-sg"
  network_id = yandex_vpc_network.hw.id

  ingress {
    protocol          = "TCP"
    port              = 8080
    security_group_id = yandex_vpc_security_group.alb.id
  }
  ingress {
    protocol          = "TCP"
    port              = 22
    security_group_id = yandex_vpc_security_group.test.id
  }
  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "test" {
  name        = "hw4-test-vm"
  hostname    = "test-vm"
  platform_id = "standard-v3"
  zone        = var.zone

  resources {
    cores         = 2
    memory        = 1
    core_fraction = 20
  }
  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 10
    }
  }
  network_interface {
    subnet_id          = yandex_vpc_subnet.hw.id
    ip_address         = "10.10.0.20"
    nat                = true
    security_group_ids = [yandex_vpc_security_group.test.id]
  }
  metadata = {
    ssh-keys       = "ubuntu:${trimspace(file(pathexpand(var.ssh_public_key_path)))}"
    enable-oslogin = "false"
  }
}

resource "yandex_compute_instance" "backend" {
  for_each    = local.backends
  name        = "hw4-${each.key}"
  hostname    = each.key
  platform_id = "standard-v3"
  zone        = var.zone

  resources {
    cores         = 2
    memory        = 1
    core_fraction = 20
  }
  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = each.key == "vm-1" ? "network-ssd" : "network-hdd"
      size     = 10
    }
  }
  network_interface {
    subnet_id          = yandex_vpc_subnet.hw.id
    ip_address         = each.value
    nat                = false
    security_group_ids = [yandex_vpc_security_group.backend.id]
  }
  metadata = {
    ssh-keys       = "ubuntu:${trimspace(file(pathexpand(var.ssh_public_key_path)))}"
    enable-oslogin = "false"
    user-data = "#cloud-config\n${yamlencode({
      write_files = [
        { path = "/opt/hw4/server.py", permissions = "0644", content = file("${path.module}/server.py") },
        { path = "/etc/systemd/system/hw4-web.service", permissions = "0644", content = templatefile("${path.module}/web.service.tftpl", { instance_name = each.key }) }
      ]
      runcmd = [["systemctl", "daemon-reload"], ["systemctl", "enable", "--now", "hw4-web.service"]]
    })}"
  }
}

resource "yandex_alb_target_group" "hw" {
  name = "hw4-targets"
  dynamic "target" {
    for_each = yandex_compute_instance.backend
    content {
      subnet_id  = yandex_vpc_subnet.hw.id
      ip_address = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_alb_backend_group" "hw" {
  name = "hw4-backends"
  http_backend {
    name             = "web"
    weight           = 1
    port             = 8080
    target_group_ids = [yandex_alb_target_group.hw.id]
    load_balancing_config {
      mode = "ROUND_ROBIN"
    }
    healthcheck {
      timeout             = "2s"
      interval            = "5s"
      healthcheck_port    = 8080
      healthy_threshold   = 2
      unhealthy_threshold = 2
      http_healthcheck {
        path = "/health"
      }
    }
  }
}

resource "yandex_alb_http_router" "hw" {
  name = "hw4-router"
}

resource "yandex_alb_virtual_host" "hw" {
  name           = "hw4-host"
  http_router_id = yandex_alb_http_router.hw.id
  route {
    name = "all"
    http_route {
      http_route_action {
        backend_group_id = yandex_alb_backend_group.hw.id
        timeout          = "5s"
      }
    }
  }
}

resource "yandex_alb_load_balancer" "hw" {
  name               = "hw4-alb"
  network_id         = yandex_vpc_network.hw.id
  security_group_ids = [yandex_vpc_security_group.alb.id]
  allocation_policy {
    location {
      zone_id   = var.zone
      subnet_id = yandex_vpc_subnet.hw.id
    }
  }
  listener {
    name = "http"
    endpoint {
      address {
        external_ipv4_address {}
      }
      ports = [80]
    }
    http {
      handler {
        http_router_id = yandex_alb_http_router.hw.id
      }
    }
  }
  depends_on = [yandex_alb_virtual_host.hw]
}

output "subnet_cidr" {
  value = local.subnet_cidr
}
output "test_public_ip" {
  value = yandex_compute_instance.test.network_interface[0].nat_ip_address
}
output "test_private_ip" {
  value = yandex_compute_instance.test.network_interface[0].ip_address
}
output "backend_private_ips" {
  value = { for name, vm in yandex_compute_instance.backend : name => vm.network_interface[0].ip_address }
}
output "alb_id" {
  value = yandex_alb_load_balancer.hw.id
}
