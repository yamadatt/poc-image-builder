# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

EC2 Image Builder で RHEL 10.2 の AMI を作り、その AMI から EC2 を起動する PoC。README、コメント、テストのエラーメッセージは日本語。

## コマンド

AWS を使わない確認（コマンドはリポジトリのルートから）:

```bash
terraform fmt -check -recursive infra

cd infra/image-builder && terraform init -backend=false && terraform test   # app-ec2 も同様
terraform test -filter=tests/pipeline.tftest.hcl   # ファイル単位で実行（run ブロック単位の指定はできない）

awstoe validate --documents components/common.yaml,components/java.yaml,components/online.yaml
```

`awstoe` がない環境では、コンポーネントのコマンドを `registry.access.redhat.com/ubi10/ubi:10.2` のコンテナで実行して確かめる。コンテナには systemd がないので、`systemctl` を使う手順と、CloudWatch Agent の RPM の `posttrans` は失敗する。`tests/local/exec-bash-subset.yaml` は `common.yaml` の一部を手で写したものなので、元を変えたら合わせて直す。

AWS を使う操作（プロファイル `default`、`ap-northeast-1`。課金されるので、実行前に確認を取る）:

```bash
cd infra/image-builder
terraform init -reconfigure   # -backend=false で init した後は必要
terraform apply
aws imagebuilder start-image-pipeline-execution --image-pipeline-arn "$(terraform output -raw image_pipeline_arn)" \
  --region ap-northeast-1 --profile default
```

ビルドは約12分。ログは CloudWatch Logs の `/aws/imagebuilder/rhel10-poc-online-recipe`。AMI を作るために Image Builder がビルド用インスタンスを停止するのは正常な動作。

## 構成

state を分けた2つのスタックがある（backend は S3）。

- `infra/image-builder`: VPC、IAM、コンポーネント、パイプラインを作る。
- `infra/app-ec2`: 最新の AMI から EC2 を1台起動する。

スタック間は Terraform の参照ではなく、名前の取り決めでつながる。

- サブネットと SG の ID は、SSM パラメータ `/rhel10-poc/network/*` で渡す。
- AMI はパイプラインが作るので state に入らない。`app-ec2` はタグ `Project=rhel10-poc`・`Role=online` と名前 `rhel10-poc-online-*` で検索する。

コンポーネント（`components/<名前>.yaml`）は、サーバ種別をまたいで共有できるように `infra/image-builder/main.tf` の `local.components` で定義する。`modules/image_pipeline` はコンポーネントの ARN のリストを受け取り、サーバ種別ごとに1回呼ぶ（現在はオンライン用の `online_pipeline` だけ）。並べた順に実行されるので、`common` を先頭にする。サーバ種別を足すときは、`Role` タグで AMI を区別する。

## 変更するときの決まり

- Image Builder のリソースは Terraform で作成・変更・削除する。`amazon-ec2-image-builder` スキル（`.claude/skills/`）は AWS CLI での手順なので、調査と後始末の確認に使う。AMI とスナップショットは Terraform の管理外。
- コンポーネントを変えたら、`local.components` の `version` と、それを使うレシピの `recipe_version` の両方を上げる。同じバージョンのままでは反映されない。
- 導入や設定を足したら、同じファイルの test フェーズに検証を足す。ファイルの中身ではなく、有効な値（`sshd -T`、`sysctl -n`、`systemctl is-active` など）を確認する。
- AWS に送る文字列（`description`、名前、タグ）は ASCII にする。日本語の `description` は AMI の作成で失敗する。YAML の中身と Terraform の変数の説明は日本語でよい。
- OS は 10.2 に固定している。`base_ami_id` と、`common.yaml` の `releasever`（build と test）はそろえる。
- 外部から取得するパッケージは、バージョンを固定し、署名かハッシュを確認する。
- `systems_manager_agent { uninstall_after_build = false }` を消すと、EC2 に SSM で接続できなくなる。
- sshd の drop-in は `00-` で始める。先に読んだ値が使われるため。
- 導入するものを変えたら、README の「できる AMI」「どのファイルが何を入れるか」も直す。

`middle.md` はミドルウェア導入の検討メモで、Git の管理対象外。
