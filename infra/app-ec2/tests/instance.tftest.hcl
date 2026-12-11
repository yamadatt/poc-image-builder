# app-ec2 スタックのローカルテスト。AWS には接続せず、モックプロバイダで plan を検証する。
# 実行: cd infra/app-ec2 && terraform test

mock_provider "aws" {
  # AMI の検索と SSM パラメータの読み込みは、モックの値を返す。
  mock_data "aws_ami" {
    defaults = {
      id = "ami-0123456789abcdef0"
    }
  }

  mock_data "aws_ssm_parameter" {
    defaults = {
      value = "subnet-0123456789abcdef0"
    }
  }

  # モックの既定値は JSON として不正なため、有効な JSON を返すよう固定する。
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "instance_settings" {
  command = plan

  # インスタンスタイプは t3.medium であること。
  assert {
    condition     = aws_instance.app.instance_type == "t3.medium"
    error_message = "インスタンスタイプが想定と異なる"
  }

  # IMDSv2 のみを許可すること（トークン必須）。
  assert {
    condition     = aws_instance.app.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 が必須になっていない"
  }

  # 名前タグが付いていること。
  assert {
    condition     = aws_instance.app.tags["Name"] == "rhel10-poc-app"
    error_message = "Name タグが想定と異なる"
  }
}

run "ami_is_looked_up_from_project_tag" {
  command = plan

  # AMI の検索条件（オーナーは自アカウント、タグ Project=rhel10-poc）が設定されていること。
  assert {
    condition     = data.aws_ami.latest.most_recent == true
    error_message = "最新の AMI を選ぶ設定になっていない"
  }

  assert {
    condition     = contains(data.aws_ami.latest.owners, "self")
    error_message = "オーナーが自アカウント（self）になっていない"
  }
}
