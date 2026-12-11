# RHEL 10 Image Builder PoC

EC2 Image Builder で RHEL 10 の AMI を作り、OS設定とパッケージ導入が実際に反映されたかを、
test フェーズで自動検証する PoC です。インフラは Terraform、処理内容は AWSTOE コンポーネント YAML で管理します。
作成したAMIから EC2 を1台起動し、そのインスタンスで動作を確認します。

## 構成

```
components/rhel10-baseline.yaml     AWSTOE コンポーネント（build: 設定適用 / test: 検証）
infra/
  image-builder/                    スタック1: AMI を作る
    versions.tf / main.tf / outputs.tf
    modules/
      network/          VPC、パブリックサブネット、IGW、ルートテーブル、SG
      iam/              ビルド用インスタンスのロールとプロファイル
      image_pipeline/   コンポーネント、レシピ、インフラ構成、配布、パイプライン
  app-ec2/                          スタック2: 作成されたAMIから EC2 を起動する
    versions.tf / main.tf / outputs.tf
```

## 考え方: 2つのスタックに分ける

Image Builder のビルドは、パイプラインが一時的に EC2 を起動して行い、終わると終了します。
そのため「AMIを作る処理」と「AMIから EC2 を動かす処理」は、ライフサイクルが違うので別々の Terraform スタックにしています。

| スタック | 役割 | 変更するタイミング |
|---|---|---|
| `image-builder` | ネットワーク、IAM、Image Builder の定義を作る。パイプラインがAMIを作る | OS設定、パッケージ、バージョンを変えたとき |
| `app-ec2` | 最新のAMIから EC2 を1台起動する | AMIを作り直したあと、動作を確認したいとき |

2つのスタックは、**state を共有しません**。片方の変更が、もう片方に直接影響しないようにしています。
値の受け渡しは次の2通りです。

- **AMI**: `app-ec2` が `data "aws_ami"` で検索します。AMI のオーナーが自アカウントで、タグ `Project=rhel10-poc` と名前 `rhel10-poc-*` を持つ、作成日時が最新のものを選びます。
- **サブネットと SG**: `image-builder` が SSM パラメータに書き込み、`app-ec2` が読みます。

| SSM パラメータ | 書き込み元 | 読み込み元 | 内容 |
|---|---|---|---|
| `/rhel10-poc/network/subnet-id` | `image-builder`（Terraform） | `app-ec2` | 起動先のサブネット |
| `/rhel10-poc/network/security-group-id` | `image-builder`（Terraform） | `app-ec2` | 起動先の SG |

AMI は Terraform の state に入りません。そのため `app-ec2` は、AMI を ID で直接指定せず、タグで検索します。
検索条件は、パイプラインが付ける名前（配布設定の `rhel10-poc-{{ imagebuilder:buildDate }}`）とタグ（`Project=rhel10-poc`）に合わせてあります。

## 前提

1. **RHEL 10 の購読**（AWS Marketplace）
   - 使用するAMI: `RHEL-10.2.0_HVM-20261201-x86_64-0-Hourly2-GP3`（Red Hat アカウント所有、`ami-00e8676cfe0ef99fc`）
   - 購読していない場合、ビルドは失敗します。Marketplace の Red Hat Enterprise Linux 10 製品を購読し、**時間課金（Hourly）**で単価を確認してください。
   - 同じ製品の AMI ID は、リージョンごとに異なる場合があります。
2. Terraform 1.5 以上、AWS CLI（認証済み）。どちらも AWS の **`default` プロファイル**を使います（両スタックの `versions.tf` と、AWS CLI のコマンドで指定）。
   - 別のプロファイルを使う場合は、両スタックの `versions.tf` の `profile` を変えてください。
   - 確認: `aws sts get-caller-identity --profile default`
3. 作成されるネットワーク: PoC 専用の VPC（`10.20.0.0/16`）、パブリックサブネット、IGW。既存の VPC は使いません（既定VPCがないリージョンでも動きます）。

AMI ID の確認（読み取りのみ）:

```bash
aws ec2 describe-images --region ap-northeast-1 --owners 309956199498 \
  --filters "Name=name,Values=RHEL-10*" "Name=architecture,Values=x86_64" "Name=state,Values=available" \
  --query 'sort_by(Images,&CreationDate)[-5:].[ImageId,Name,CreationDate]' --output table
```

## 手順

設定値（AMI ID、バージョン、インスタンスタイプ、リージョンなど）は、各スタックの `main.tf` のモジュール呼び出しに直接書いてあります。変数ファイルはありません。

### 1. image-builder: AMI を作る

```bash
cd infra/image-builder
terraform init
terraform plan
terraform apply
```

パイプラインは **手動実行のみ**（スケジュールなし）です。実行:

```bash
ARN=$(terraform output -raw image_pipeline_arn)
aws imagebuilder start-image-pipeline-execution --image-pipeline-arn "$ARN"
```

進行状況と結果の確認（作成日時は JST で表示）:

```bash
aws imagebuilder list-image-pipeline-images --image-pipeline-arn "$ARN" --profile default --output json \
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

AWS の API は時刻を UTC で返すため、上のコマンドで JST に変換しています（Python 3.9 以降が必要）。

ビルドが成功すると、AMI が作成され、タグ `Project=rhel10-poc` と名前 `rhel10-poc-<日時>` が付きます。

- build フェーズが失敗すると、`terminate_instance_on_failure` に応じてインスタンスが終了または残ります。
- test フェーズが失敗すると、AMI は作成されません。詳細はコンソールの Image Builder → イメージ → ログで確認します。
- 失敗を調査したい場合は `terminate_instance_on_failure = false` にして `apply` し直すと、インスタンスを残せます（課金が続くので、調査後は終了させてください）。

### 2. app-ec2: AMI から EC2 を起動する

**AMI が1つ作られてから**実行してください。AMI がないと `data "aws_ami"` が一致せず plan が失敗します。
サブネットと SG の SSM パラメータは、`image-builder` を apply した時点で作られています。

```bash
cd infra/app-ec2
terraform init
terraform plan
terraform apply
```

起動したインスタンスの確認（Session Manager を使うので、SSH の鍵は不要です）:

```bash
INSTANCE_ID=$(terraform output -raw instance_id)
aws ssm send-command --instance-ids "$INSTANCE_ID" \
  --document-name AWS-RunShellScript \
  --parameters 'commands=["cat /etc/redhat-release","timedatectl show -p Timezone --value","rpm -q chrony jq tmux","sshd -T | grep -i permitrootlogin"]'
```

`send-command` の結果は `aws ssm get-command-invocation` で取得できます。

### AMI を作り直したとき

1. `image-builder` で `image_version` を上げて `apply`（`components/` を変えた場合）
2. パイプラインを再実行 → 新しいAMIが作られる
3. `app-ec2` で `terraform apply` → 最新のAMIを検索し直すので、インスタンスが作り直されます

## 変更時のルール

- `components/rhel10-baseline.yaml` を変更したら、`image-builder/main.tf` の `image_version` を上げてください（例: `1.0.0` → `1.0.1`）。
  コンポーネントとレシピの両方にこの値が使われます。同じバージョンでは内容が更新されません。
- 検証項目は `test` フェーズにまとめます。新しい設定を追加したら、対応する検証も追加してください。
- AMI の検索条件（タグ `Project`、名前 `rhel10-poc-*`）は、`image-builder` の配布設定と `app-ec2/main.tf` で同じ値を使っています。変えるときは両方を直してください。
- SSM パラメータ名（`/rhel10-poc/network/...`）は、`image-builder/main.tf` と `app-ec2/main.tf` の両方で同じ値を使っています。変えるときは両方を直してください。

## 課金について

- **Marketplace（RHEL 10）**
  - 時間課金（Hourly）の場合、購読時には料金は発生しません。ソフトウェア料金は、そのAMIから EC2 インスタンスを起動している時間に対して発生します。EC2 の料金は別に請求されます。
  - 年額課金（Annual）を選ぶと、購読時に1年分が前払いで請求されます。**必ず時間課金（Hourly）を選んでください。**
  - ビルド用・テスト用インスタンスも起動扱いのため、ビルド時間の分だけ RHEL の時間課金が発生します。
  - 出力AMIには Marketplace の製品コードが引き継がれます。そのAMIから起動したインスタンス（`app-ec2`）も時間課金の対象です。検証後は必ず削除してください。
  - 購読の解除方法は、本READMEでは確認できていません。AWS Marketplace の「Manage subscriptions」画面で確認してください。
- **EC2 / Image Builder**
  - ビルド用インスタンス（既定 `t3.medium`）、`app-ec2` のインスタンス（`t3.medium`）、EBS、スナップショットに課金されます。
  - `terminate_instance_on_failure = false` にすると、失敗したインスタンスが残り、課金が続きます。
- **ネットワーク**: VPC、サブネット、IGW、ルートテーブル、SG は無料です。
- **確認方法**: AWS Billing（Cost Explorer）で、EC2 と Marketplace の請求を確認してください。

## 後始末（課金を止める）

Terraform は**パイプラインが作ったAMIとスナップショットを削除しません**。手動で削除してください。
順序は、**`app-ec2` → AMI → `image-builder`** です。

```bash
# 1. app-ec2 を削除（インスタンスが終了する）
cd infra/app-ec2 && terraform destroy

# 2. タグで AMI を確認し、AMI を deregister、関連スナップショットを delete-snapshot
aws ec2 describe-images --owners self \
  --filters "Name=tag:Project,Values=rhel10-poc" \
  --query 'Images[].[ImageId,Name,CreationDate]' --output table
# 各 AMI の ID を確認し、aws ec2 deregister-image、aws ec2 delete-snapshot で削除

# 3. image-builder を削除（SSM パラメータ2つも削除される）
cd ../image-builder && terraform destroy
```

## 注意点（未検証事項）

- 本PoCは、AWS アカウントでの実行をまだ行っていません。`terraform validate` と `image-builder` の `terraform plan` のみ通過しています。`app-ec2` は、AMI が作られるまで plan できません。
- `supported_os_versions` の値 `Red Hat Enterprise Linux 10` は、実際の apply で受け付けられるかを確認してください。
- `UpdateOS` は RHEL 10 の dnf リポジトリ設定に依存します。実行結果で確認してください。
- `data "aws_ami"` の検索条件（タグと名前）で、パイプラインのAMIが正しく選ばれることを、実行で確認してください。
