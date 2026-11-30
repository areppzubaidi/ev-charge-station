variable "my_ip" {
  description = "Your public IP address for SSH access, with no CIDR suffix. Pass it explicitly: -var=\"my_ip=$(curl -s https://checkip.amazonaws.com)\""
  type        = string

  # No default on purpose. A committed default was a single address from one network, which meant a
  # clone could open SSH to an IP the reader does not control — or silently lock them out of their own
  # instance. Failing fast with a clear message is the cheaper mistake.
  validation {
    condition     = can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}$", var.my_ip))
    error_message = "my_ip must be one IPv4 address with no CIDR suffix, for example 203.0.113.10."
  }
}

variable "instance_type" {
  description = "Instance type for the web servers. t2.micro keeps this inside a free-tier account."
  type        = string
  default     = "t2.micro"
}
