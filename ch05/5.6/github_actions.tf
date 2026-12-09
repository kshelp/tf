# =============================================================================
# github_actions.tf — GitHub Actions가 ECR에 이미지를 push할 때 맡는 IAM 역할 (OIDC)
# -----------------------------------------------------------------------------
# 구성도 images/architecture-eks-argocd.png
#   tf-apps GitHub Actions(docker-publish.yml) ──docker push──▶ Amazon ECR (<env>-web, <env>-was)
#   워크플로는 AWS Access Key 없이 GitHub OIDC 토큰으로 이 역할을 맡는다.
#
# 이 파일은 다음을 만든다.
#   1) GitHub OIDC 공급자 (github_create_oidc_provider = true일 때만, 아니면 기존 공급자 조회)
#   2) IAM 역할 + 신뢰 정책: gitops_repo_url 저장소의 github_branch 브랜치 워크플로만 역할을 맡을 수 있다
#   3) 인라인 정책: 모든 환경(var.environments)의 web·was 리포지토리에만 push 허용
#
# 인증 흐름: 워크플로가 GitHub에서 OIDC 토큰(JWT)을 받음 → STS AssumeRoleWithWebIdentity
#            → AWS가 공급자로 토큰 서명을 검증하고 신뢰 정책의 aud·sub 조건 확인 → 임시 자격 증명 발급
#
# OIDC 공급자는 계정당 하나, 워크플로의 Secret AWS_ROLE_ARN도 하나이므로 계정 공통 리소스다.
# deployers.tf와 같이 var.env == var.deployers_env 인 워크스페이스(기본 dev)에서만 만들고,
# Environment 태그가 붙지 않도록 별칭 프로바이더 aws.account로 만든다(versions.tf).
# 끄려면 github_actions_ecr = false.
#
# 등록: gh secret set AWS_ROLE_ARN --repo <owner>/<repo> --body "$(terraform output -raw github_actions_role_arn)"
# =============================================================================

data "aws_iam_openid_connect_provider" "github" {
  count = local.create_github_actions && !var.github_create_oidc_provider ? 1 : 0

  url = "https://${local.github_oidc_host}"
}

locals {
  create_github_actions = local.create_deployers && var.github_actions_ecr

  # GitHub Actions OIDC 토큰 발급자(issuer) 호스트. 공급자 URL과 신뢰 정책 조건 키(<host>:aud, <host>:sub)에 쓰인다
  github_oidc_host = "token.actions.githubusercontent.com"

  # gitops_repo_url(https://github.com/<owner>/<repo>.git)에서 owner/repo를 꺼낸다
  github_repository = trimsuffix(trimprefix(var.gitops_repo_url, "https://github.com/"), ".git")

  # github_actions_role_name이 null이면 저장소 이름으로 만든다. 예: kshelp/tf-apps → github-actions-tf-apps-ecr
  github_actions_role_name = coalesce(var.github_actions_role_name, "github-actions-${split("/", local.github_repository)[1]}-ecr")

  # 허용할 sub 클레임: 기존 형식(repo:<owner>/<repo>)과 immutable subject 형식(repo:<owner>@<id>/<repo>@<id>)
  # compact()가 빈 문자열을 빼므로 github_sub_claim_prefix가 ""이면 기존 형식만 남는다.
  # StringEquals에 값을 여러 개 주면 그중 하나만 맞아도 된다(OR)
  github_sub_claims = [
    for prefix in compact(["repo:${local.github_repository}", var.github_sub_claim_prefix]) :
    "${prefix}:ref:refs/heads/${var.github_branch}"
  ]

  # 새로 만든 공급자와 조회한 기존 공급자 중 실제로 있는 쪽의 ARN
  github_oidc_provider_arn = !local.create_github_actions ? null : (
    var.github_create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  )

  # 모든 환경의 web·was 리포지토리 ARN (ecr.tf의 이름 규칙 <env>-<앱>과 같다)
  # 리포지토리는 환경마다 다른 워크스페이스에서 만들어지므로 data 소스로 조회하지 않고 ARN을 직접 만든다
  github_ecr_repository_arns = [
    for pair in setproduct(keys(var.environments), local.ecr_apps) :
    "arn:${local.partition}:ecr:${var.region}:${local.account_id}:repository/${pair[0]}-${pair[1]}"
  ]
}

# ---------- 1) GitHub OIDC 공급자 (계정당 하나) ----------
# 같은 URL의 공급자는 계정에 하나만 만들 수 있으므로 "새로 만들기(resource)"와 "기존 것 조회(data)" 중 하나만 쓴다.
# 확인: aws iam list-open-id-connect-providers
resource "aws_iam_openid_connect_provider" "github" {
  provider = aws.account
  count    = local.create_github_actions && var.github_create_oidc_provider ? 1 : 0

  url = "https://${local.github_oidc_host}"

  # 토큰의 aud(대상) 클레임으로 허용할 값. aws-actions/configure-aws-credentials의 기본값
  client_id_list = ["sts.amazonaws.com"]

  # thumbprint_list 생략: AWS가 GitHub OIDC의 인증서를 자체 신뢰 CA로 검증한다
}

# ---------- 2) IAM 역할: 신뢰 정책 ----------
data "aws_iam_policy_document" "github_actions_trust" {
  count = local.create_github_actions ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    # aud: AWS STS용으로 발급된 토큰인지 확인
    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    # sub: 어느 저장소·브랜치의 워크플로인지 확인. 없으면 GitHub의 아무 저장소나 역할을 맡을 수 있다
    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_host}:sub"
      values   = local.github_sub_claims
    }
  }
}

resource "aws_iam_role" "github_actions_ecr" {
  provider = aws.account
  count    = local.create_github_actions ? 1 : 0

  name               = local.github_actions_role_name
  description        = "GitHub Actions (${local.github_repository}) ECR push"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust[0].json

  # 임시 자격 증명의 최대 유효 시간(초). 워크플로의 role-duration-seconds가 이 값을 넘으면 역할을 맡지 못한다
  max_session_duration = 3600
}

# ---------- 3) IAM 역할: ECR push 권한 ----------
data "aws_iam_policy_document" "github_actions_ecr_push" {
  count = local.create_github_actions ? 1 : 0

  # docker login용 토큰 발급. 리소스 단위 권한을 지원하지 않아 "*"
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPush"
    actions = [
      "ecr:DescribeImages",              # 같은 태그가 있는지 확인 (Check existing tag 단계)
      "ecr:BatchCheckLayerAvailability", # 레이어가 이미 올라가 있는지 확인
      "ecr:BatchGetImage",               # 기존 이미지 매니페스트 조회
      "ecr:InitiateLayerUpload",         # 레이어 업로드 시작
      "ecr:UploadLayerPart",             # 레이어 조각 업로드
      "ecr:CompleteLayerUpload",         # 레이어 업로드 완료
      "ecr:PutImage",                    # 이미지 매니페스트·태그 등록
    ]
    resources = local.github_ecr_repository_arns
  }
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  provider = aws.account
  count    = local.create_github_actions ? 1 : 0

  name   = "ecr-push"
  role   = aws_iam_role.github_actions_ecr[0].id
  policy = data.aws_iam_policy_document.github_actions_ecr_push[0].json
}
