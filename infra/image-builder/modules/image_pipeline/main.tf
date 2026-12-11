# Image Builder のリソース: コンポーネント、レシピ、インフラ構成、配布設定、パイプライン。

resource "aws_imagebuilder_component" "this" {
  name                  = "${var.name_prefix}-baseline"
  description           = "RHEL 10 OS configuration, package installation and verification"
  platform              = "Linux"
  version               = var.image_version
  supported_os_versions = ["Red Hat Enterprise Linux 10"]
  data                  = var.component_document
}

resource "aws_imagebuilder_image_recipe" "this" {
  name         = "${var.name_prefix}-recipe"
  description  = "RHEL 10 base image with the baseline component applied"
  version      = var.image_version
  parent_image = var.base_ami_id

  component {
    component_arn = aws_imagebuilder_component.this.arn
  }

  # false: ビルド中に Image Builder が入れた SSM エージェントを AMI に残す。
  # 残さないと AMI に SSM エージェントがなく、app-ec2 の EC2 に SSM で接続できない。
  systems_manager_agent {
    uninstall_after_build = false
  }
}

resource "aws_imagebuilder_infrastructure_configuration" "this" {
  name                          = "${var.name_prefix}-infra"
  description                   = "Small build/test instances for the RHEL 10 PoC"
  instance_profile_name         = var.instance_profile_name
  instance_types                = [var.instance_type]
  subnet_id                     = var.subnet_id
  security_group_ids            = [var.security_group_id]
  terminate_instance_on_failure = var.terminate_instance_on_failure
}

resource "aws_imagebuilder_distribution_configuration" "this" {
  name        = "${var.name_prefix}-distribution"
  description = "Output AMI naming for the RHEL 10 PoC"

  distribution {
    region = var.region

    ami_distribution_configuration {
      name = "${var.name_prefix}-{{ imagebuilder:buildDate }}"

      ami_tags = {
        Project = var.name_prefix
      }
    }
  }
}

# 手動実行のみ（スケジュールなし）。実行コマンド:
#   aws imagebuilder start-image-pipeline-execution --image-pipeline-arn <出力の image_pipeline_arn>
resource "aws_imagebuilder_image_pipeline" "this" {
  name                             = "${var.name_prefix}-pipeline"
  description                      = "Manually started RHEL 10 baseline pipeline"
  image_recipe_arn                 = aws_imagebuilder_image_recipe.this.arn
  infrastructure_configuration_arn = aws_imagebuilder_infrastructure_configuration.this.arn
  distribution_configuration_arn   = aws_imagebuilder_distribution_configuration.this.arn
  status                           = "ENABLED"

  lifecycle {
    replace_triggered_by = [
      aws_imagebuilder_image_recipe.this,
    ]
  }
}
