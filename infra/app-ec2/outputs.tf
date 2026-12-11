output "instance_id" {
  description = "app インスタンスの ID。aws ssm start-session や send-command で使う。"
  value       = aws_instance.app.id
}

output "source_ami_id" {
  description = "インスタンスの起動元になった AMI の ID。"
  value       = aws_instance.app.ami
}
