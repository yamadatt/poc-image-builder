output "subnet_id" {
  description = "ビルド・テスト用パブリックサブネットの ID。"
  value       = aws_subnet.public.id
}

output "security_group_id" {
  description = "ビルド・テスト用セキュリティグループの ID。"
  value       = aws_security_group.image_builder.id
}
