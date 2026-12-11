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

run "component_documents_are_valid" {
  command = plan

  assert {
    condition = alltrue([
      for key in keys(local.components) :
      yamldecode(file("${path.root}/../../components/${key}.yaml")).name == key
    ])
    error_message = "コンポーネントの name がファイル名と異なる"
  }

  assert {
    condition = alltrue([
      for key in keys(local.components) :
      toset([for p in yamldecode(file("${path.root}/../../components/${key}.yaml")).phases : p.name if length(p.steps) > 0]) == toset(["build", "test"])
    ])
    error_message = "ステップを持つ build と test の両フェーズがそろっていないコンポーネントがある"
  }
}

run "online_recipe_runs_common_first" {
  command = plan

  assert {
    condition     = join(",", local.online_components) == "common,java,online"
    error_message = "オンラインのコンポーネントの構成か順序が想定と異なる"
  }
}

# plan 全体がエラーなく完了すること（モジュール間の配線と、リソースの設定値の検証を兼ねる）。
run "plan_succeeds_with_mocked_provider" {
  command = plan
}
