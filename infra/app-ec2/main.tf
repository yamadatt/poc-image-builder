# app-ec2 スタック: image-builder スタックが作成した AMI から EC2 インスタンスを 1 台起動する。
#
# 入力:
#   AMI          このアカウントが所有する最新の AMI。タグ Project=rhel10-poc と Role=online、名前 rhel10-poc-online-* で検索
#                （image-builder のパイプラインが作成）
#   サブネット、SG  image-builder スタックが SSM パラメータストアに書き込んだ値
#
# パイプラインが AMI を 1 つ以上作成した後にだけ、このスタックを apply すること。

data "aws_ami" "latest" {
  most_recent = true
  owners      = ["self"]

  filter {
    name   = "tag:Project"
    values = ["rhel10-poc"]
  }

  filter {
    name   = "tag:Role"
    values = ["online"]
  }

  filter {
    name   = "name"
    values = ["rhel10-poc-online-*"]
  }
}

data "aws_ssm_parameter" "subnet_id" {
  name = "/rhel10-poc/network/subnet-id"
}

data "aws_ssm_parameter" "security_group_id" {
  name = "/rhel10-poc/network/security-group-id"
}

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# Systems Manager から接続できるようにする。SSH は不要。
resource "aws_iam_role" "app" {
  name               = "rhel10-poc-app"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
}

resource "aws_iam_role_policy_attachment" "app_ssm" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "app" {
  name = "rhel10-poc-app"
  role = aws_iam_role.app.name
}

resource "aws_instance" "app" {
  ami                    = data.aws_ami.latest.id
  instance_type          = "t3.medium"
  subnet_id              = data.aws_ssm_parameter.subnet_id.value
  vpc_security_group_ids = [data.aws_ssm_parameter.security_group_id.value]
  iam_instance_profile   = aws_iam_instance_profile.app.name

  # IMDSv2 のみを許可する。
  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "rhel10-poc-app"
  }
}
