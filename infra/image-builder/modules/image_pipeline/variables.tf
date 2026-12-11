variable "name_prefix" {
  description = "リソース名の接頭辞。"
  type        = string
}

variable "region" {
  description = "出力 AMI を配布するリージョン。"
  type        = string
}

variable "base_ami_id" {
  description = "イメージレシピのベースとなる AMI の ID。"
  type        = string
}

variable "image_version" {
  description = "コンポーネントとイメージレシピに付与するセマンティックバージョン。"
  type        = string
}

variable "component_document" {
  description = "AWSTOE コンポーネント YAML ドキュメントの内容。"
  type        = string
}

variable "instance_type" {
  description = "ビルド・テスト用インスタンスの EC2 インスタンスタイプ。"
  type        = string
}

variable "subnet_id" {
  description = "ビルド・テスト用インスタンスを起動するサブネット。"
  type        = string
}

variable "security_group_id" {
  description = "ビルド・テスト用インスタンスにアタッチするセキュリティグループ。"
  type        = string
}

variable "instance_profile_name" {
  description = "ビルド・テスト用インスタンスにアタッチするインスタンスプロファイル。"
  type        = string
}

variable "terminate_instance_on_failure" {
  description = "パイプラインが失敗したとき、ビルド・テスト用インスタンスを終了するかどうか。"
  type        = bool
}
