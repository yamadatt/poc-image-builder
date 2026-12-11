# RHEL 10 Image Builder PoC

EC2 Image Builder で RHEL 10 の AMI を作り、その AMI から EC2 を起動する PoC です。
設定とパッケージが本当に反映されたかは、Image Builder の test フェーズで自動検証します。

```
terraform apply          パイプライン実行            terraform apply
(image-builder)   ──▶   AMI を作成して検証   ──▶   (app-ec2) AMI から EC2 を起動
```

## 目次

- [できる AMI](#できる-ami)
- [どのファイルが何を入れるか](#どのファイルが何を入れるか)
- [使い方](#使い方)
- [後始末](#後始末)
- [設定を変える](#設定を変える)
- [テスト](#テスト)
- [しくみ](#しくみ)
- [料金](#料金)

## できる AMI

| 項目 | 内容 |
|---|---|
| 用途 | オンライン処理サーバ（`common` + `java` + `online` のコンポーネント） |
| OS | RHEL 10.2 に固定。ビルド時に `UpdateOS` で 10.2 の範囲で更新 |
| パッケージ | `chrony`、`jq`、`tmux` |
| エージェント | CloudWatch Agent 1.300075.0b2061（未設定・未起動）、ADOT Java Agent 2.33.0（`/opt/aws/adot/`） |
| Java | OpenJDK 21 |
| Web サーバ | Apache HTTP Server 2.4（`httpd` を有効化） |
| タイムゾーン | `Asia/Tokyo` |
| sshd | `PermitRootLogin no`、`MaxAuthTries 3`、`X11Forwarding no` |
| sysctl | `accept_redirects`、`send_redirects` を 0 |
| サービス | `chronyd` を有効化 |
| SSM エージェント | AMI に残す |

## どのファイルが何を入れるか

オンライン処理サーバの AMI は、次の3つのファイルを上から順に実行して作ります。

### `components/common.yaml`（全サーバ共通）

| インストールするもの | 内容 |
|---|---|
| OS の更新 | `UpdateOS` で RHEL 10.2 の範囲の最新にする（先に `releasever` を 10.2 に固定） |
| `chrony`、`jq`、`tmux` | `dnf` で導入。`chronyd` は有効化する |
| CloudWatch Agent 1.300075.0b2061 | AWS の配布元から取得し、署名を確認して導入。設定も有効化もしない |

インストール以外に、タイムゾーン、sshd、sysctl の OS 設定もこのファイルで行います（値は[できる AMI](#できる-ami)を参照）。

### `components/java.yaml`（Java を使うサーバ）

| インストールするもの | 内容 |
|---|---|
| OpenJDK 21 | `java-21-openjdk-headless` を `dnf` で導入 |
| ADOT Java Agent 2.33.0 | GitHub のリリースから JAR を取得し、ハッシュを確認して `/opt/aws/adot/` に置く。JVM への指定はしない |

### `components/online.yaml`（オンライン処理サーバ）

| インストールするもの | 内容 |
|---|---|
| Apache HTTP Server 2.4 | `httpd` を `dnf` で導入し、有効化する |

SSM エージェントはコンポーネントではなく、レシピの `systems_manager_agent`（`infra/image-builder/modules/image_pipeline/main.tf`）で AMI に残します。

**別途ライセンスの購入が必要な製品は導入していません。** JBoss EAP、HULFT、JobCenter などの商用製品は入れていません。
ただし、OS の RHEL は有償です。この PoC では時間課金の AMI を使うので、料金は EC2 の利用料に含まれます（[料金](#料金)）。

## 使い方

### 使ったもの

| ツール | バージョン | 用途 |
|---|---|---|
| Terraform | 1.17.2 | インフラの管理（1.10 以上が必要） |
| AWS プロバイダー | 6.75.0 | 同上 |
| AWS CLI | 2.40.3 | パイプラインの実行、状況の確認 |
| AWSTOE | 1.0.23464.0 | コンポーネントの構文チェック |
| Docker | 29.9.3 | コンポーネントの一部を手元で実行 |

AWS CLI は認証済みの `default` プロファイル、リージョンは `ap-northeast-1` を使っています。
別のプロファイルを使う場合は、両スタックの `versions.tf` の `profile`（backend と provider の2か所）を変えてください。

### 手順 0: state 用の S3 バケットを作る（最初の1回だけ）

バケット名は全世界で一意である必要があります。アカウント ID などは名前に入れないでください。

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

作ったら、両スタックの `versions.tf` の `bucket` をこのバケット名に書き換えます。

- `infra/image-builder/versions.tf`
- `infra/app-ec2/versions.tf`

### 手順 1: AMI を作る

インフラを作ります。

```bash
cd infra/image-builder
terraform init
terraform apply
```

パイプラインを実行します（スケジュールはなく、手動実行のみです）。

```bash
ARN=$(terraform output -raw image_pipeline_arn)
aws imagebuilder start-image-pipeline-execution --image-pipeline-arn "$ARN" \
  --region ap-northeast-1 --profile default
```

状況を確認します。`AVAILABLE` になれば完成で、目安は約12分です。

```bash
aws imagebuilder list-image-pipeline-images --image-pipeline-arn "$ARN" \
  --region ap-northeast-1 --profile default \
  --query 'imageSummaryList[].[state.status,arn,dateCreated]' --output table
```

作成日時は UTC で表示されます（JST は9時間後）。

AMI の名前は `rhel10-poc-online-<日時>`、タグは `Project=rhel10-poc` と `Role=online` です。名前の日時も UTC です。

<details>
<summary>ビルドが失敗した場合</summary>

| 見るもの | 場所 |
|---|---|
| 失敗の理由 | `aws imagebuilder get-image --image-build-version-arn <ARN>` の `image.state.reason` |
| コマンドの出力と各ステップの時間 | CloudWatch Logs の `/aws/imagebuilder/rhel10-poc-online-recipe` |

- test フェーズは AMI を作った後に実行されます。そのため、**失敗した回の AMI がアカウントに残ることがあります**（`Project` タグは付きません）。[後始末](#後始末)の手順で確認してください。
- ビルド・テスト用インスタンスを残して調べたい場合は、`terminate_instance_on_failure = false` にして `apply` し直します。残っている間は課金されるので、調査後は終了させてください。

</details>

### 手順 2: AMI から EC2 を起動する

AMI ができてから実行します。AMI がないと plan が失敗します。

```bash
cd ../app-ec2
terraform init
terraform apply
```

### 手順 3: EC2 の中身を確認する

SSH は使わず、Session Manager 経由で確認します。起動から接続できるまで、少し待ってください。

```bash
INSTANCE_ID=$(terraform output -raw instance_id)

COMMAND_ID=$(aws ssm send-command --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript \
  --parameters 'commands=["cat /etc/redhat-release","timedatectl show -p Timezone --value","rpm -q chrony jq tmux amazon-cloudwatch-agent java-21-openjdk-headless httpd","java -version 2>&1","ls /opt/aws/adot","systemctl is-active httpd","sshd -T | grep -i -e permitrootlogin -e maxauthtries -e x11forwarding","systemctl is-active chronyd"]' \
  --region ap-northeast-1 --profile default \
  --query 'Command.CommandId' --output text)

aws ssm get-command-invocation --command-id "$COMMAND_ID" --instance-id "$INSTANCE_ID" \
  --region ap-northeast-1 --profile default \
  --query '[Status,StandardOutputContent]' --output text
```

## 後始末

Terraform はパイプラインが作った AMI とスナップショットを削除しません。
**`app-ec2` → AMI → `image-builder`** の順に削除してください。コマンドはリポジトリのルートから実行します。

1. EC2 を削除する

```bash
cd infra/app-ec2 && terraform destroy
```

2. AMI とスナップショットを一覧する

失敗した回の AMI にはタグが付かないので、タグで絞らずに確認します。

```bash
aws ec2 describe-images --owners self --region ap-northeast-1 --profile default \
  --query 'Images[].[ImageId,Name,CreationDate,BlockDeviceMappings[0].Ebs.SnapshotId]' --output table
aws ec2 describe-snapshots --owner-ids self --region ap-northeast-1 --profile default \
  --query 'Snapshots[].[SnapshotId,StartTime,Description]' --output table
```

3. この PoC のもの（名前が `rhel10-poc-` で始まる）だけを削除する

```bash
aws ec2 deregister-image --image-id <AMI ID> --region ap-northeast-1 --profile default
aws ec2 delete-snapshot --snapshot-id <スナップショット ID> --region ap-northeast-1 --profile default
```

4. 残りのインフラを削除する

```bash
cd ../image-builder && terraform destroy
```

次のものは残ります。不要なら手動で削除してください。

- CloudWatch Logs のロググループ `/aws/imagebuilder/rhel10-poc-online-recipe`
- コンポーネントを分ける前の構成で作ったもの（AMI `rhel10-poc-<日時>`、ロググループ `/aws/imagebuilder/rhel10-poc-recipe`）
- Image Builder のイメージ（ビルドの実行結果）
- state 用の S3 バケット

## 設定を変える

### 変更を反映する手順

1. `infra/image-builder/main.tf` のバージョンを上げます（例: `1.0.0` → `1.0.1`）。同じバージョンのままでは内容が更新されません。
   - `components/<名前>.yaml` を変えた場合: `local.components` のそのコンポーネントの `version` と、それを使うレシピの `recipe_version`
   - ベース AMI やレシピの設定を変えた場合: `recipe_version`
2. `image-builder` で `terraform apply` して、パイプラインを実行します。
3. `app-ec2` で `terraform apply` すると、最新の AMI でインスタンスが作り直されます。

### 守ること

| ルール | 守らないと |
|---|---|
| AWS に送る文字列（`description`、名前、タグ）は ASCII にする | レシピの `description` が日本語だと、AMI の作成（`CreateImage`）で失敗する |
| `systems_manager_agent { uninstall_after_build = false }` を消さない | AMI に SSM エージェントが残らず、EC2 に接続できなくなる |
| sshd の drop-in は `00-` で始める | sshd は基本的に最初に読んだ値を使うので、先に読まれる RHEL 既定の `50-redhat.conf` の値が使われる |
| AMI の検索条件と SSM パラメータ名は、両スタックで同じ値にする | `app-ec2` が AMI やサブネットを見つけられない |
| 外部から取得するパッケージはバージョンを固定し、署名かハッシュを確認する | ビルドのたびに中身が変わる可能性がある |

コメントと Terraform の変数の説明は日本語で問題ありません。

設定を追加したら、test フェーズに検証も追加してください。ファイルの中身ではなく、`sshd -T` や `sysctl -n` で有効な値を確認します。

### ベース AMI を選ぶ

`infra/image-builder/main.tf` の `base_ami_id` で指定します。現在は `ami-00e8676cfe0ef99fc`（`RHEL-10.2.0_HVM-20261201-x86_64-0-Hourly2-GP3`）です。

OS は 10.2 に固定しています。別のマイナーバージョンにする場合は、`base_ami_id` と、`components/common.yaml` の `releasever`（build と test）を合わせて直してください。AMI ID はリージョンごとに異なります。

```bash
aws ec2 describe-images --region ap-northeast-1 --profile default --owners 309956199498 \
  --filters "Name=name,Values=RHEL-10*" "Name=architecture,Values=x86_64" "Name=state,Values=available" \
  --query 'sort_by(Images,&Name)[].[ImageId,Name,CreationDate]' --output table
```

公開日が一番新しい AMI が、一番新しいマイナーバージョンとは限りません。名前のバージョンを見て選んでください。

## テスト

どれも AWS を使わずに実行できます。最終確認はパイプラインで行ってください。

### Terraform

モックプロバイダーで plan を検証します。AWS 側の制約までは確認できません。

```bash
cd infra/image-builder && terraform init -backend=false && terraform test
cd ../app-ec2 && terraform init -backend=false && terraform test
```

### コンポーネントの構文

[AWSTOE](https://docs.aws.amazon.com/imagebuilder/latest/userguide/toe-get-started.html) を使います。

```bash
awstoe validate --documents components/common.yaml,components/java.yaml,components/online.yaml
```

### コンポーネントの一部を実行

`tests/local/exec-bash-subset.yaml` は、`components/common.yaml` のうち UBI 10 のコンテナで動く部分だけを抜き出したものです。`java.yaml` と `online.yaml` は含みません。

```bash
docker run --rm \
  -v "<awstoe のパス>:/usr/local/bin/awstoe:ro" \
  -v "$PWD/tests/local:/work:ro" \
  registry.access.redhat.com/ubi10/ubi:latest \
  /usr/local/bin/awstoe run --documents /work/exec-bash-subset.yaml
```

コンテナには systemd も sshd もないので、OS 設定の確認はできません。sshd の確認は設定ファイルの中身を見ているだけです。

## しくみ

### ディレクトリ

```
components/                       AWSTOE コンポーネント（build: 導入・設定 / test: 検証）
  common.yaml                     全サーバ共通
  java.yaml                       Java を使うサーバ（オンライン、バッチ）
  online.yaml                     オンライン処理サーバ
infra/
  image-builder/                  スタック1: AMI を作る
    modules/
      network/                    VPC、パブリックサブネット、IGW、ルートテーブル、SG
      iam/                        ビルド用インスタンスのロールとプロファイル
      image_pipeline/             レシピ、インフラ構成、配布、パイプライン
    tests/                        terraform test
  app-ec2/                        スタック2: AMI から EC2 を起動する
    tests/                        terraform test
tests/local/                      コンテナで動かす用の、コンポーネントの一部
```

ネットワークは PoC 専用の VPC（`10.20.0.0/16`）を作ります。既存の VPC は使いません。

### 2つのスタックに分ける理由

「AMI を作る処理」と「AMI から EC2 を動かす処理」はライフサイクルが違うので、state を分けています。

| スタック | 役割 | 変更するタイミング |
|---|---|---|
| `image-builder` | ネットワーク、IAM、Image Builder の定義を作る | OS 設定、パッケージ、ベース AMI を変えたとき |
| `app-ec2` | 最新の AMI から EC2 を1台起動する | AMI の動作を確認したいとき |

### スタック間の値の受け渡し

| 値 | 渡し方 |
|---|---|
| AMI | `app-ec2` が `data "aws_ami"` で検索する。自アカウントの AMI で、タグ `Project=rhel10-poc`・`Role=online` と名前 `rhel10-poc-online-*` を持つ最新のもの |
| サブネット | SSM パラメータ `/rhel10-poc/network/subnet-id` |
| セキュリティグループ | SSM パラメータ `/rhel10-poc/network/security-group-id` |

AMI はパイプラインが作るので、Terraform の state には入りません。

## 料金

| 対象 | かかる料金 |
|---|---|
| EC2 | ビルド用・テスト用インスタンスと `app-ec2` のインスタンス（いずれも `t3.medium`） |
| RHEL | 上のインスタンスの起動時間に応じて、EC2 の料金としてかかる |
| ストレージ | EBS、AMI のスナップショット |
| パブリック IPv4 アドレス | インスタンスに付くアドレスの[時間料金](https://aws.amazon.com/vpc/pricing/) |
| その他 | state 用の S3 バケット、CloudWatch Logs の保存料金 |

- VPC、サブネット、IGW、ルートテーブル、SG は無料です。
- ベース AMI は Red Hat が公開している時間課金（`Hourly2`）の AMI で、Marketplace の製品コードは付いていません。
- 請求は AWS Billing（Cost Explorer）で確認してください。
