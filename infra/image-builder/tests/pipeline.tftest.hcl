# image-builder スタックのローカルテスト。AWS には接続せず、モックプロバイダで plan を検証する。
# 実行: cd infra/image-builder && terraform test
#
# 注意: 作成されるリソースの ARN などは plan の時点では確定しないため、ここでは検証しない。
#       検証は、plan の時点で値が確定するもの（YAML の内容、モジュールの配線）に限る。

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["ap-northeast-1a", "ap-northeast-1c"]
    }
  }

  # モックの既定値は JSON として不正なため、有効な JSON を返すよう固定する。
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "component_document_is_valid" {
  command = plan

  assert {
    condition     = yamldecode(file("${path.root}/../../components/rhel10-baseline.yaml")).name == "rhel10-baseline"
    error_message = "コンポーネントの name が想定と異なる"
  }

  assert {
    condition     = contains([for p in yamldecode(file("${path.root}/../../components/rhel10-baseline.yaml")).phases : p.name], "build")
    error_message = "build フェーズがない"
  }

  assert {
    condition     = contains([for p in yamldecode(file("${path.root}/../../components/rhel10-baseline.yaml")).phases : p.name], "test")
    error_message = "test フェーズがない"
  }

  assert {
    condition     = length([for p in yamldecode(file("${path.root}/../../components/rhel10-baseline.yaml")).phases : p if p.name == "test"][0].steps) > 0
    error_message = "test フェーズにステップがない"
  }
}

# plan 全体がエラーなく完了すること（モジュール間の配線と、リソースの設定値の検証を兼ねる）。
run "plan_succeeds_with_mocked_provider" {
  command = plan
}
