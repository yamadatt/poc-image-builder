# Image Builder のリソース: レシピ、インフラ構成、配布設定、パイプライン。
# コンポーネントは複数のパイプラインで共有するので、呼び出し側で作成して ARN を渡す。

resource "aws_imagebuilder_image_recipe" "this" {
  name         = "${var.name_prefix}-recipe"
  description  = var.recipe_description
  version      = var.recipe_version
  parent_image = var.base_ami_id

  # 並べた順に実行される。
  dynamic "component" {
    for_each = var.component_arns

    content {
      component_arn = component.value
    }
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

      ami_tags = var.ami_tags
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
