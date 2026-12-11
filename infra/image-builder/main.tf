# image-builder スタックのルートモジュール: RHEL 10 の AMI を作成する。
#
#   network        VPC、パブリックサブネット、IGW、セキュリティグループ
#   iam            ビルド・テスト用インスタンスのロールとインスタンスプロファイル
#   image_pipeline コンポーネント、レシピ、インフラ構成、配布設定、パイプライン
#
# app-ec2 スタックが使うサブネットと SG の ID は、SSM パラメータストアに書き込む
# （下の aws_ssm_parameter リソースを参照）。
# AMI は app-ec2 がデータソース（タグ Project=rhel10-poc）で検索する。

module "network" {
  source = "./modules/network"

  name_prefix = "rhel10-poc"
  vpc_cidr    = "10.20.0.0/16"
}

module "iam" {
  source = "./modules/iam"

  name_prefix = "rhel10-poc"
}

module "image_pipeline" {
  source = "./modules/image_pipeline"

  name_prefix = "rhel10-poc"
  region      = "ap-northeast-1"

  # AWS Marketplace の RHEL 10（x86_64）AMI。時間課金（Hourly）、ap-northeast-1 のもの。
  base_ami_id = "ami-08ea1f581767a0fc6"

  # components/rhel10-baseline.yaml を変更するたびに、この値を上げる。
  # 1.0.1: 1.0.0 のリソースは description が日本語のまま AWS に作られ、AMI 作成（CreateImage）が
  # ASCII 以外の文字を拒否したため、英語の description で作り直す。
  # 1.0.2: sshd の drop-in 名を 00-poc-baseline.conf に変更（RHEL 既定の 50-redhat.conf が
  # X11Forwarding yes を設定しており、後に読まれる 90- では上書きできなかったため）。
  # 1.0.3: レシピに systems_manager_agent（uninstall_after_build = false）を追加し、AMI に SSM エージェントを残す。
  # 1.0.4: ベース AMI を RHEL 10.2（ami-00e8676cfe0ef99fc）から 10.3 GA（ami-08ea1f581767a0fc6）に変更。
  image_version = "1.0.4"

  component_document = file("${path.root}/../../components/rhel10-baseline.yaml")

  # 課金を抑えるため、小さいサイズにする。
  instance_type = "t3.medium"

  # 失敗したビルド・テスト用インスタンスを調査用に残すなら false にする（課金が続く）。
  terminate_instance_on_failure = true

  subnet_id             = module.network.subnet_id
  security_group_id     = module.network.security_group_id
  instance_profile_name = module.iam.instance_profile_name
}

# app-ec2 スタックとの取り決め。パラメータ名は app-ec2/main.tf と一致させること。
resource "aws_ssm_parameter" "subnet_id" {
  name  = "/rhel10-poc/network/subnet-id"
  type  = "String"
  value = module.network.subnet_id
}

resource "aws_ssm_parameter" "security_group_id" {
  name  = "/rhel10-poc/network/security-group-id"
  type  = "String"
  value = module.network.security_group_id
}
