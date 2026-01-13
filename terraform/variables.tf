variable "project_id" {
  type        = string
  description = "Project's ID on Google Cloud"
}

variable "ssh_pub_key_file" {
  type        = string
  description = "SSH public key's path"
}

variable "ssh_user" {
  type        = string
  description = "SSH username for the VM"
  default     = "ubuntu"
}
