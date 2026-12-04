variable "my_ip_cidr" {
  description = "Your public IP in CIDR form (x.x.x.x/32), the only source allowed to reach the cluster API"
  type        = string
  validation {
    condition     = can(cidrhost(var.my_ip_cidr, 0)) && endswith(var.my_ip_cidr, "/32")
    error_message = "Use a single IP in /32 form, e.g. 203.0.113.10/32."
  }
}
