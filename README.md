# RHEL 10 Image Builder PoC

EC2 Image Builder で RHEL 10 の AMI を作り、OS設定とパッケージ導入が実際に反映されたかを test フェーズで自動検証する PoC です。
作成した AMI から EC2 を1台起動して、中身を確認します。
インフラは Terraform、処理内容は AWSTOE コンポーネント YAML で管理します。

AMI に入るもの:

| 項目 | 内容 |
|---|---|
| OS | RHEL 10（ベース AMI は 10.3）。ビルド時に `UpdateOS` で更新 |
| パッケージ | `chrony`、`jq`、`tmux` |
| タイムゾーン | `Asia/Tokyo` |
| sshd | `PermitRootLogin no`、`MaxAuthTries 3`、`X11Forwarding no` |
| sysctl | `accept_redirects`、`send_redirects` を 0 |
| サービス | `chronyd` を有効化 |
| SSM エージェント | AMI に残す |

## 構成

```
components/rhel10-baseline.yaml     AWSTOE コンポーネント（build: 設定適用 / test: 検証）
infra/
  backend.hcl.example               state 用バケット名の見本
  image-builder/                    スタック1: AMI を作る
    versions.tf / main.tf / outputs.tf
    modules/
      network/          VPC、パブリックサブネット、IGW、ルートテーブル、SG
      iam/              ビルド用インスタンスのロールとプロファイル
      image_pipeline/   コンポーネント、レシピ、インフラ構成、配布、パイプライン
    tests/              terraform test
  app-ec2/                          スタック2: 作成された AMI から EC2 を起動する
    versions.tf / main.tf / outputs.tf
    tests/              terraform test
tests/local/            コンテナで動かす用の、コンポーネントの一部
```

## 考え方: 2つのスタックに分ける

Image Builder のビルドは、パイプラインが一時的に EC2 を起動して行い、終わると終了します。
「AMI を作る処理」と「AMI から EC2 を動かす処理」はライフサイクルが違うので、別々の Terraform スタックにしています。

| スタック | 役割 | 変更するタイミング |
|---|---|---|
| `image-builder` | ネットワーク、IAM、Image Builder の定義を作る。パイプラインが AMI を作る | OS 設定、パッケージ、ベース AMI を変えたとき |
| `app-ec2` | 最新の AMI から EC2 を1台起動する | AMI を作り直したあと、動作を確認したいとき |

2つのスタックは state を共有しません。値の受け渡しは次の2通りです。

- **AMI**: `app-ec2` が `data "aws_ami"` で検索します。オーナーが自アカウントで、タグ `Project=rhel10-poc` と名前 `rhel10-poc-*` を持つ、作成日時が最新のものを選びます。AMI はパイプラインが作るので、Terraform の state には入りません。
- **サブネットと SG**: `image-builder` が SSM パラメータに書き込み、`app-ec2` が読みます。

| SSM パラメータ | 内容 |
|---|---|
| `/rhel10-poc/network/subnet-id` | 起動先のサブネット |
| `/rhel10-poc/network/security-group-id` | 起動先の SG |

## 前提

1. Terraform 1.10 以上（S3 backend の `use_lockfile` を使うため）
2. AWS CLI（認証済み）。両スタックもコマンドも AWS の `default` プロファイル、`ap-northeast-1` を使います。
   - 別のプロファイルを使う場合は、両スタックの `versions.tf` の `profile`（backend と provider の2か所）を変えてください。
   - 確認: `aws sts get-caller-identity --profile default`
3. Python 3.9 以上（実行状況を JST で表示する場合）

ネットワークは PoC 専用の VPC（`10.20.0.0/16`）を作ります。既存の VPC は使いません。

## 手順

### 0. state 用の S3 バケットを作る（最初の1回だけ）

state は S3 に保存します。バケットは Terraform の管理外なので、`terraform init` の前に作ってください。

バケット名は全世界で一意である必要があります。バケット名はリポジトリに入れず、`infra/backend.hcl`（git の管理外）に書きます。

```bash
BUCKET=<自分のバケット名>

aws s3api create-bucket --bucket "$BUCKET" --region ap-northeast-1 \
  --create-bucket-configuration LocationConstraint=ap-northeast-1 --profile default
aws s3api put-bucket-versioning --bucket "$BUCKET" \
  --versioning-configuration Status=Enabled --profile default
aws s3api put-public-access-block --bucket "$BUCKET" --profile default \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

作ったバケット名を、`infra/backend.hcl` に書きます。

```bash
cp infra/backend.hcl.example infra/backend.hcl
# infra/backend.hcl の bucket を、作ったバケット名に書き換える
```

### 1. image-builder: AMI を作る

```bash
cd infra/image-builder
terraform init -backend-config=../backend.hcl
terraform plan
terraform apply
```

パイプラインは手動実行のみ（スケジュールなし）です。

```bash
ARN=$(terraform output -raw image_pipeline_arn)
aws imagebuilder start-image-pipeline-execution --image-pipeline-arn "$ARN" \
  --region ap-northeast-1 --profile default
```

進行状況と結果の確認（作成日時は JST で表示）:

```bash
aws imagebuilder list-image-pipeline-images --image-pipeline-arn "$ARN" \
  --region ap-northeast-1 --profile default --output json \
  | python3 -c '
import json, sys
from datetime import datetime
from zoneinfo import ZoneInfo
JST = ZoneInfo("Asia/Tokyo")
for img in json.load(sys.stdin)["imageSummaryList"]:
    created = datetime.fromisoformat(img["dateCreated"].replace("Z", "+00:00"))
    print(img["state"]["status"], img["arn"], created.astimezone(JST).strftime("%Y-%m-%d %H:%M:%S JST"))
'
```

- 状態が `AVAILABLE` になれば完成です。時間の目安は約13分です（10.3 ベース、`t3.medium` で1回測った値）。更新するパッケージが増えると長くなります。
- AMI の名前は `rhel10-poc-<日時>` で、タグ `Project=rhel10-poc` が付きます。**名前の日時は UTC** です（JST は9時間後）。

失敗した場合の確認先:

| 見るもの | 場所 |
|---|---|
| 失敗の理由 | `aws imagebuilder get-image --image-build-version-arn <ARN>` の `image.state.reason` |
| コマンドの出力と各ステップの時間 | CloudWatch Logs の `/aws/imagebuilder/rhel10-poc-recipe` |

- test フェーズの失敗は、AMI を作った後に起きます。**失敗した回の AMI がアカウントに残ることがあります**（`Project` タグは付きません）。後始末の手順で確認してください。
- 失敗したビルド・テスト用インスタンスを調べたい場合は、`terminate_instance_on_failure = false` にして `apply` し直します。インスタンスが残る間は課金が続くので、調査後は終了させてください。

### 2. app-ec2: AMI から EC2 を起動する

AMI が1つできてから実行してください。AMI がないと `data "aws_ami"` が一致せず、plan が失敗します。

```bash
cd infra/app-ec2
terraform init -backend-config=../backend.hcl
terraform plan
terraform apply
```

中身の確認は Session Manager 経由で行います。SSH の鍵もインバウンドの許可もありません。起動から接続できるまで、少し待ってください。

```bash
INSTANCE_ID=$(terraform output -raw instance_id)

COMMAND_ID=$(aws ssm send-command --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript \
  --parameters 'commands=["cat /etc/redhat-release","timedatectl show -p Timezone --value","rpm -q chrony jq tmux","sshd -T | grep -i -e permitrootlogin -e maxauthtries -e x11forwarding","systemctl is-active chronyd"]' \
  --region ap-northeast-1 --profile default \
  --query 'Command.CommandId' --output text)

aws ssm get-command-invocation --command-id "$COMMAND_ID" --instance-id "$INSTANCE_ID" \
  --region ap-northeast-1 --profile default \
  --query '[Status,StandardOutputContent]' --output text
```

## AMI を作り直すとき

1. `components/`、ベース AMI、レシピの設定を変えたら、`image-builder/main.tf` の `image_version` を上げます（例: `1.0.4` → `1.0.5`）。同じバージョンでは内容が更新されません。
2. `image-builder` で `terraform apply` して、パイプラインを再実行します。
3. `app-ec2` で `terraform apply` すると、最新の AMI を検索し直してインスタンスを作り直します。

## 変更するときの注意

- 検証項目は test フェーズにまとめます。設定を追加したら、対応する検証も追加してください。ファイルの中身ではなく、`sshd -T` や `sysctl -n` のように有効な値を確認します。
- sshd は基本的に最初に読んだ値を使います。drop-in は、RHEL 既定の `50-redhat.conf` より先に読まれる名前（`00-`）にしています。
- **AWS に送る文字列（`description`、名前、タグ）は ASCII にしてください。** レシピの `description` が日本語だと、AMI の作成（`CreateImage`）で失敗します。コメントと Terraform の変数の説明は日本語で問題ありません。
- レシピの `systems_manager_agent { uninstall_after_build = false }` は消さないでください。消すと AMI に SSM エージェントが残らず、`app-ec2` の EC2 に接続できなくなります。
- AMI の検索条件（タグ `Project`、名前 `rhel10-poc-*`）と SSM パラメータ名は、2つのスタックで同じ値を使っています。変えるときは両方を直してください。

### ベース AMI を選ぶ

`image-builder/main.tf` の `base_ami_id` に直接書いています。現在は `ami-08ea1f581767a0fc6`（`RHEL-10.3.0_HVM_GA-20261123-x86_64-0-Hourly2-GP3`、ap-northeast-1）です。

```bash
aws ec2 describe-images --region ap-northeast-1 --profile default --owners 309956199498 \
  --filters "Name=name,Values=RHEL-10*" "Name=architecture,Values=x86_64" "Name=state,Values=available" \
  --query 'sort_by(Images,&Name)[].[ImageId,Name,CreationDate]' --output table
```

公開日が一番新しい AMI が、一番新しいマイナーバージョンとは限りません。名前のバージョンも見て選んでください。AMI ID はリージョンごとに異なります。

## テスト

### Terraform（AWS に接続しない）

モックプロバイダーで plan を検証します。AWS 側の制約までは確認できません。

```bash
cd infra/image-builder && terraform init -backend=false && terraform test
cd ../app-ec2 && terraform init -backend=false && terraform test
```

### コンポーネント（手元で確認）

[AWSTOE](https://docs.aws.amazon.com/imagebuilder/latest/userguide/toe-get-started.html) を入れると、構文を確認できます。

```bash
awstoe validate --documents components/rhel10-baseline.yaml
```

`tests/local/exec-bash-subset.yaml` は、UBI 10 のコンテナで動く部分だけを抜き出したものです。

```bash
docker run --rm \
  -v "<awstoe のパス>:/usr/local/bin/awstoe:ro" \
  -v "$PWD/tests/local:/work:ro" \
  registry.access.redhat.com/ubi10/ubi:latest \
  /usr/local/bin/awstoe run --documents /work/exec-bash-subset.yaml
```

コンテナには systemd も sshd もないので、OS 設定の確認はできません。sshd は設定ファイルの中身を見ているだけです。最終確認はパイプラインで行ってください。

## 課金について

- **RHEL**: ベース AMI は Red Hat が公開している時間課金（`Hourly2`）の AMI です。Marketplace の製品コードは付いていません。RHEL の料金は、EC2 の料金として起動時間に応じてかかります。
  - ビルド用・テスト用インスタンスと、出力した AMI から起動した `app-ec2` のインスタンスも対象です。
- **EC2**: ビルド用・テスト用インスタンスと `app-ec2` のインスタンス（いずれも `t3.medium`）、EBS、AMI のスナップショットに課金されます。
- **パブリック IPv4 アドレス**: インスタンスに付くアドレスには[時間料金](https://aws.amazon.com/vpc/pricing/)がかかります。VPC、サブネット、IGW、ルートテーブル、SG は無料です。
- **その他**: state 用の S3 バケットと CloudWatch Logs に、保存量に応じた料金がかかります。
- **確認方法**: AWS Billing（Cost Explorer）で確認してください。

## 後始末（課金を止める）

Terraform は、パイプラインが作った AMI とスナップショットを削除しません。順序は **`app-ec2` → AMI → `image-builder`** です。

```bash
# 1. app-ec2 を削除する（インスタンスが終了する）
cd infra/app-ec2 && terraform destroy

# 2. 自分の AMI とスナップショットを一覧する
#    失敗した回の AMI にはタグが付かないので、タグで絞らない
aws ec2 describe-images --owners self --region ap-northeast-1 --profile default \
  --query 'Images[].[ImageId,Name,CreationDate,BlockDeviceMappings[0].Ebs.SnapshotId]' --output table
aws ec2 describe-snapshots --owner-ids self --region ap-northeast-1 --profile default \
  --query 'Snapshots[].[SnapshotId,StartTime,Description]' --output table

# 3. この PoC のもの（名前が rhel10-poc- で始まる）だけを削除する
aws ec2 deregister-image --image-id <AMI ID> --region ap-northeast-1 --profile default
aws ec2 delete-snapshot --snapshot-id <スナップショット ID> --region ap-northeast-1 --profile default

# 4. image-builder を削除する
cd ../image-builder && terraform destroy
```

次のものは `terraform destroy` の後も残ります。不要なら手動で削除してください。

- CloudWatch Logs のロググループ `/aws/imagebuilder/rhel10-poc-recipe`
- Image Builder のイメージ（ビルドの実行結果）
- state 用の S3 バケット
