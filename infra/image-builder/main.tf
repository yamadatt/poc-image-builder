# image-builder スタックのルートモジュール: RHEL 10 の AMI を作成する。
#
#   network        VPC、パブリックサブネット、IGW、セキュリティグループ
#   iam            ビルド・テスト用インスタンスのロールとインスタンスプロファイル
#   online_pipeline  オンライン処理サーバ用のレシピ、インフラ構成、配布設定、パイプライン
#
# コンポーネントはサーバ種別をまたいで共有するので、このファイルで定義する。
#
# app-ec2 スタックが使うサブネットと SG の ID は、SSM パラメータストアに書き込む
# （下の aws_ssm_parameter リソースを参照）。
# AMI は app-ec2 がデータソース（タグ Project=rhel10-poc、Role=online）で検索する。

module "network" {
  source = "./modules/network"

  name_prefix = "rhel10-poc"
  vpc_cidr    = "10.20.0.0/16"
}

module "iam" {
  source = "./modules/iam"

  name_prefix = "rhel10-poc"
}

locals {
  # components/<キー>.yaml を変更するたびに、そのコンポーネントの version を上げる。
  # 使っているレシピの recipe_version も合わせて上げる。
  components = {
    common = {
      version     = "1.0.0"
      description = "Common OS configuration, packages and agents"
    }
    java = {
      version     = "1.0.0"
      description = "OpenJDK 21 and ADOT Java agent"
    }
    online = {
      version     = "1.0.0"
      description = "Apache HTTP Server for online servers"
    }
  }

  # オンライン処理サーバのレシピに含めるコンポーネント（実行順）。
  online_components = ["common", "java", "online"]
}

resource "aws_imagebuilder_component" "this" {
  for_each = local.components

  name                  = "rhel10-poc-${each.key}"
  description           = each.value.description
  platform              = "Linux"
  version               = each.value.version
  supported_os_versions = ["Red Hat Enterprise Linux 10"]
  data                  = file("${path.root}/../../components/${each.key}.yaml")
}

module "online_pipeline" {
  source = "./modules/image_pipeline"

  name_prefix = "rhel10-poc-online"
  region      = "ap-northeast-1"

  # AWS Marketplace の RHEL 10.2（x86_64）AMI。時間課金（Hourly）、ap-northeast-1 のもの。
  # マイナーバージョンは components/common.yaml でも固定しているので、変える場合は両方を直す。
  base_ami_id = "ami-00e8676cfe0ef99fc"

  recipe_version     = "1.0.0"
  recipe_description = "RHEL 10 online server image"
  component_arns     = [for name in local.online_components : aws_imagebuilder_component.this[name].arn]

  # app-ec2 スタックはこのタグで AMI を検索する。
  ami_tags = {
    Project = "rhel10-poc"
    Role    = "online"
  }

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
