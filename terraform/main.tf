terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = "us-west1"
  zone    = "us-west1-b"
}

resource "google_compute_network" "vpc_network" {
  name                    = "honeypot-network"
  auto_create_subnetworks = false
  mtu                     = 1460
}

resource "google_compute_firewall" "honeypot_allow" {
  name    = "honeypot-allow"
  network = google_compute_network.vpc_network.name

  allow {
    protocol = "tcp"
    ports = [
      "22",
      "80",
      "22222"
    ]
  }

  source_ranges = ["0.0.0.0/0"]
}

resource "google_compute_subnetwork" "default" {
  name          = "honeypot-subnet"
  ip_cidr_range = "10.0.1.0/24"
  region        = "us-west1"
  network       = google_compute_network.vpc_network.id
}

resource "google_compute_instance" "default" {
  name         = "honeypot-vm"
  machine_type = "e2-micro"
  zone         = "us-west1-b"
  tags         = ["ssh"]
  metadata = {
    ssh-keys       = "${var.ssh_user}:${file(var.ssh_pub_key_file)}"
    startup-script = <<-EOF
        #!/bin/bash
        set -e
        if ! grep -q '^Port 22222' /etc/ssh/sshd_config; then
          echo 'Port 22222' >> /etc/ssh/sshd_config
        fi
        systemctl restart ssh || true
      EOF
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = 30
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.default.id
    access_config {}
  }
}
