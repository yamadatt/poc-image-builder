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

variable "recipe_version" {
  description = "イメージレシピに付与するセマンティックバージョン。"
  type        = string
}

variable "recipe_description" {
  description = "イメージレシピの説明（ASCII のみ）。"
  type        = string
}

variable "component_arns" {
  description = "レシピに含めるコンポーネントの ARN。並べた順に実行される。"
  type        = list(string)
}

variable "ami_tags" {
  description = "出力 AMI に付けるタグ。"
  type        = map(string)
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
