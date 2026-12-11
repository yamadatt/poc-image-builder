output "instance_profile_name" {
  description = "ビルド・テスト用インスタンスにアタッチするインスタンスプロファイルの名前。"
  value       = aws_iam_instance_profile.image_builder.name
}
