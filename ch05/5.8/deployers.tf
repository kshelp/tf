# =============================================================================
# deployers.tf — 환경별 배포 사용자·역할·권한 경계, State 버킷
# -----------------------------------------------------------------------------
# 이 파일은 다음을 만든다.
#   1) State 버킷 tfstate-<계정 ID>-<리전> (버전 관리, 암호화, 퍼블릭 차단, TLS 강제)
#   2) 배포 역할 정책 tf-deployer-<env>, 권한 경계 tf-boundary-<env>
#   3) 배포 역할 tf-deployer-<env> (신뢰 정책은 해당 사용자만 허용, 옵션: MFA 필수)
#   4) 사용자 dev·stg·prod와 자기 배포 역할을 맡는 인라인 정책, admin = true인 사용자에 AdministratorAccess
#   5) 콘솔 로그인 초기 암호, 암호 변경 권한 IAMUserChangePassword (실습용)
#
# 계정 전체에 하나만 있어야 하는 리소스이므로 var.env == var.deployers_env 인 워크스페이스(기본 dev)에서만
# 만든다. stg·prod 워크스페이스에서는 아무것도 만들지 않는다(이름 충돌 방지).
# 끄려면 deployers_env = null.
#
# 태그: 5.6 기본 프로바이더의 default_tags(Environment = <env>)가 붙으면 다른 환경의 배포 역할이
# State 버킷·권한 경계를 읽지 못하게 되므로(가드레일 Deny), 별칭 프로바이더 aws.account로 만든다(versions.tf).
# =============================================================================

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  partition    = data.aws_partition.current.partition
  state_bucket = coalesce(var.state_bucket_name, "tfstate-${local.account_id}-${var.region}")

  # 이 워크스페이스에서 만들 환경 목록 (deployers_env가 아니면 빈 맵)
  create_deployers = var.deployers_env != null && var.deployers_env == var.env
  deployers        = local.create_deployers ? var.environments : {}

  regional_services = ["ec2", "eks", "rds", "elasticache", "elasticloadbalancing", "autoscaling"]

  service_linked_roles = [
    "eks.amazonaws.com",
    "eks-nodegroup.amazonaws.com",
    "elasticloadbalancing.amazonaws.com",
    "autoscaling.amazonaws.com",
    "rds.amazonaws.com",
    "elasticache.amazonaws.com",
  ]

  # 배포 역할과 권한 경계에 공통으로 넣는 가드레일
  guardrails = {
    for env in keys(local.deployers) : env => [
      {
        # 다른 환경 태그가 붙은 리소스는 건드리지 않는다. 태그가 없는 리소스(AMI, 키 페어 등)는 대상이 아니다.
        Sid      = "DenyOtherEnvironmentResources"
        Effect   = "Deny"
        Action   = "*"
        Resource = "*"
        Condition = {
          StringNotEquals = { "aws:ResourceTag/Environment" = env }
          Null            = { "aws:ResourceTag/Environment" = "false" }
        }
      },
      {
        # 다른 환경 태그로 만들거나 태그를 바꾸지 못한다.
        Sid      = "DenyOtherEnvironmentTags"
        Effect   = "Deny"
        Action   = "*"
        Resource = "*"
        Condition = {
          StringNotEquals = { "aws:RequestTag/Environment" = env }
          Null            = { "aws:RequestTag/Environment" = "false" }
        }
      },
    ]
  }
}

# -----------------------------------------------------------------------------
# 1) State 버킷
#   객체 키: <state_key_prefix>/<env>/terraform.tfstate (+ .tflock, use_lockfile 잠금 파일)
#   각 배포 역할은 자기 환경의 키에만 접근할 수 있다.
#   지금 5.6은 로컬 State(워크스페이스)를 쓰므로, S3 백엔드로 옮길 때 쓰는 버킷이다.
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "state" {
  provider = aws.account
  count    = local.create_deployers ? 1 : 0

  bucket = local.state_bucket
}

resource "aws_s3_bucket_versioning" "state" {
  provider = aws.account
  count    = local.create_deployers ? 1 : 0

  bucket = aws_s3_bucket.state[0].id
  versioning_configuration {
    status = "Enabled" # State를 잘못 덮어써도 이전 버전으로 되돌릴 수 있다
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  provider = aws.account
  count    = local.create_deployers ? 1 : 0

  bucket = aws_s3_bucket.state[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  provider = aws.account
  count    = local.create_deployers ? 1 : 0

  bucket                  = aws_s3_bucket.state[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "state" {
  provider = aws.account
  count    = local.create_deployers ? 1 : 0

  bucket = aws_s3_bucket.state[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.state[0].arn, "${aws_s3_bucket.state[0].arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.state]
}

# -----------------------------------------------------------------------------
# 2) 정책
#   tf-deployer-<env> (배포 역할) 권한
#     1. 5.6의 서비스(EC2/VPC, EKS, RDS, ElastiCache, ELB, Auto Scaling)를 지정 리전에서만 허용
#     2. Route 53 (글로벌 서비스라 리전 조건 없음)
#     3. IAM: 이름이 <env>-로 시작하는 역할·인스턴스 프로파일만, 권한 경계 tf-boundary-<env>를 붙일 때만 생성·변경
#     4. 자기 환경의 State 키만 읽기/쓰기
#     5. 가드레일(Deny): Environment 태그가 다른 환경 값인 리소스는 변경·조회 불가, 다른 환경 태그로 생성 불가
#
#   tf-boundary-<env> (권한 경계): 배포 역할이 만드는 IAM 역할(EKS 클러스터·노드, bastion)의 최대 권한.
#     경계가 없으면 배포 역할이 관리자 권한 역할을 만들어 EC2에 붙이는 식으로 권한을 넘어설 수 있다.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "deployer" {
  for_each = local.deployers

  statement {
    sid       = "RegionalServices"
    actions   = [for s in local.regional_services : "${s}:*"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  statement {
    sid       = "Route53"
    actions   = ["route53:*"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadOnly"
    actions   = ["iam:Get*", "iam:List*", "kms:DescribeKey", "kms:ListAliases", "sts:GetCallerIdentity"]
    resources = ["*"]
  }

  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = local.service_linked_roles
    }
  }

  # 역할 생성·권한 변경은 권한 경계 tf-boundary-<env>가 붙어 있을 때만
  statement {
    sid = "EnvRolesWithBoundary"
    actions = [
      "iam:CreateRole",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PutRolePermissionsBoundary",
    ]
    resources = ["arn:${local.partition}:iam::${local.account_id}:role/${each.key}-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.boundary[each.key].arn]
    }
  }

  statement {
    sid = "EnvRolesManage"
    actions = [
      "iam:DeleteRole",
      "iam:UpdateRole",
      "iam:UpdateRoleDescription",
      "iam:UpdateAssumeRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
    ]
    resources = ["arn:${local.partition}:iam::${local.account_id}:role/${each.key}-*"]
  }

  statement {
    sid = "EnvInstanceProfiles"
    actions = [
      "iam:CreateInstanceProfile",
      "iam:DeleteInstanceProfile",
      "iam:AddRoleToInstanceProfile",
      "iam:RemoveRoleFromInstanceProfile",
      "iam:TagInstanceProfile",
      "iam:UntagInstanceProfile",
    ]
    resources = ["arn:${local.partition}:iam::${local.account_id}:instance-profile/${each.key}-*"]
  }

  statement {
    sid       = "PassEnvRoles"
    actions   = ["iam:PassRole"]
    resources = ["arn:${local.partition}:iam::${local.account_id}:role/${each.key}-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com", "eks.amazonaws.com"]
    }
  }

  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state[0].arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${var.state_key_prefix}/${each.key}/*"]
    }
  }

  statement {
    sid     = "StateObjects"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "${aws_s3_bucket.state[0].arn}/${var.state_key_prefix}/${each.key}/terraform.tfstate",
      "${aws_s3_bucket.state[0].arn}/${var.state_key_prefix}/${each.key}/terraform.tfstate.tflock",
    ]
  }

  # 권한 경계를 떼어 내지 못하게 한다.
  statement {
    sid       = "DenyBoundaryRemoval"
    effect    = "Deny"
    actions   = ["iam:DeleteRolePermissionsBoundary"]
    resources = ["*"]
  }

  source_policy_documents = [jsonencode({ Version = "2012-10-17", Statement = local.guardrails[each.key] })]
}

# 권한 경계: 배포 역할이 만드는 IAM 역할의 상한
# 5.6의 역할에 붙는 정책(AmazonEKSClusterPolicy, AmazonEKSWorkerNodePolicy, AmazonEKS_CNI_Policy,
# AmazonEC2ContainerRegistryReadOnly, bastion의 eks:DescribeCluster)이 필요로 하는 범위
data "aws_iam_policy_document" "boundary" {
  for_each = local.deployers

  statement {
    sid = "WorkloadServices"
    actions = [
      "ec2:*",
      "elasticloadbalancing:*",
      "autoscaling:*",
      "eks:Describe*",
      "eks:List*",
      "eks-auth:AssumeRoleForPodIdentity",
      "ecr:GetAuthorizationToken",
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:Describe*",
      "ecr:List*",
      "kms:CreateGrant",
      "kms:DescribeKey",
    ]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = local.service_linked_roles
    }
  }

  source_policy_documents = [jsonencode({ Version = "2012-10-17", Statement = local.guardrails[each.key] })]
}

resource "aws_iam_policy" "boundary" {
  provider = aws.account
  for_each = local.deployers

  name        = "tf-boundary-${each.key}"
  description = "Permissions boundary for IAM roles created by tf-deployer-${each.key}"
  policy      = data.aws_iam_policy_document.boundary[each.key].json
}

resource "aws_iam_policy" "deployer" {
  provider = aws.account
  for_each = local.deployers

  name        = "tf-deployer-${each.key}"
  description = "Deploy ch05/5.8 to the ${each.key} environment"
  policy      = data.aws_iam_policy_document.deployer[each.key].json
}

# -----------------------------------------------------------------------------
# 3) 환경별 배포 역할: tf-deployer-<env>
#   이름이 <env>-로 시작하지 않으므로 배포 역할 자신은 IAM 정책의 <env>-* 범위 밖이다(스스로 권한을 바꿀 수 없다).
#   이 역할로 5.6을 apply하면 EKS 클러스터 관리자 권한을 받는다(bootstrap_cluster_creator_admin_permissions).
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "deployer_trust" {
  for_each = local.deployers

  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_user.this[each.key].arn]
    }

    dynamic "condition" {
      for_each = each.value.require_mfa ? [1] : []
      content {
        test     = "Bool"
        variable = "aws:MultiFactorAuthPresent"
        values   = ["true"]
      }
    }
  }
}

resource "aws_iam_role" "deployer" {
  provider = aws.account
  for_each = local.deployers

  name                 = "tf-deployer-${each.key}"
  description          = "Terraform deployer for ch05/5.8 (${each.key})"
  assume_role_policy   = data.aws_iam_policy_document.deployer_trust[each.key].json
  max_session_duration = var.max_session_duration
  tags                 = { Environment = each.key }
}

resource "aws_iam_role_policy_attachment" "deployer" {
  provider = aws.account
  for_each = local.deployers

  role       = aws_iam_role.deployer[each.key].name
  policy_arn = aws_iam_policy.deployer[each.key].arn
}

# -----------------------------------------------------------------------------
# 4) 배포 사용자: 자기 환경의 배포 역할을 맡는(AssumeRole) 권한만 가진다.
#   액세스 키는 State에 secret이 평문으로 남지 않도록 테라폼 밖에서 발급한다(README 참고).
# -----------------------------------------------------------------------------
resource "aws_iam_user" "this" {
  provider = aws.account
  for_each = local.deployers

  name          = each.value.user
  force_destroy = true # 테라폼 밖에서 만든 액세스 키·MFA가 있어도 destroy 가능
  tags          = { Environment = each.key }
}

resource "aws_iam_user_policy" "assume_deployer" {
  provider = aws.account
  for_each = local.deployers

  name = "assume-tf-deployer-${each.key}"
  user = aws_iam_user.this[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["sts:AssumeRole", "sts:TagSession"]
      Resource = aws_iam_role.deployer[each.key].arn
    }]
  })
}

# 관리자 권한 (environments의 admin = true인 사용자, 기본값: dev)
#   사용자 자격 증명에 직접 붙으므로 배포 역할의 리전·IAM 이름·Environment 태그 제한과 권한 경계가 적용되지 않는다.
#   다른 환경(stg, prod) 리소스와 이 파일이 만든 사용자·역할·State 버킷도 변경할 수 있다.
resource "aws_iam_user_policy_attachment" "admin" {
  provider = aws.account
  for_each = { for env, cfg in local.deployers : env => cfg if cfg.admin }

  user       = aws_iam_user.this[each.key].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AdministratorAccess"
}

# -----------------------------------------------------------------------------
# 5) 콘솔 로그인 (실습용)
#   테라폼이 무작위 초기 암호를 만들고, 사용자는 첫 로그인 때 암호를 바꾼다.
#   주의: 초기 암호가 State에 평문으로 저장된다. 운영 환경에서는 pgp_key를 지정하거나
#         테라폼 밖에서 aws iam create-login-profile로 만든다.
#   로그인 직후에는 권한이 없으므로 역할 전환(Switch role)으로 tf-deployer-<env>를 맡는다.
# -----------------------------------------------------------------------------
resource "aws_iam_user_login_profile" "this" {
  provider = aws.account
  for_each = var.console_access ? local.deployers : {}

  user                    = aws_iam_user.this[each.key].name
  password_reset_required = true

  # 사용자가 암호를 바꿔도 테라폼이 다시 만들지 않도록 한다.
  lifecycle {
    ignore_changes = [password_length, password_reset_required, pgp_key]
  }
}

# 첫 로그인 때 암호를 바꾸려면 iam:ChangePassword 권한이 필요하다.
resource "aws_iam_user_policy_attachment" "change_password" {
  provider = aws.account
  for_each = var.console_access ? local.deployers : {}

  user       = aws_iam_user.this[each.key].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/IAMUserChangePassword"
}
