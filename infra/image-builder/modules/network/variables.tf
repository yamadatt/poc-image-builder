variable "name_prefix" {
  description = "リソース名の接頭辞。"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC の CIDR ブロック。パブリックサブネットには、このブロックの先頭の /24 を使う。"
  type        = string
}
