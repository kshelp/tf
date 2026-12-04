# =============================================================================
# ecr.tf — Amazon ECR: web·was 컨테이너 이미지 저장소
# -----------------------------------------------------------------------------
# 구성도 images/architecture-eks-argocd.png
#   tf-apps GitHub Actions ──docker push──▶ Amazon ECR (<env>-web, <env>-was)
#   ③ web·was 노드(kubelet)가 NAT 게이트웨이를 거쳐 ECR에서 이미지를 pull 한다.
#      인증은 노드 IAM 역할의 AmazonEC2ContainerRegistryReadOnly(iam.tf)로 하므로 imagePullSecrets가 필요 없다.
#
# 이미지 주소가 Git에 들어가지 않게 하는 방법
#   ECR 주소(<계정 ID>.dkr.ecr.<리전>.amazonaws.com/<env>-web)는 계정·환경마다 다르다.
#   tf-apps의 gitops/ 매니페스트에는 "image: web:<태그>"처럼 이름과 태그만 적고,
#   Argo CD Application이 kustomize images로 이름을 ECR 주소로 바꾼다(argocd.tf). 태그는 Git 값이 그대로 쓰인다.
#
# 이미지 빌드·push
#   테라폼은 리포지토리만 만든다. 이미지는 tf-apps 저장소의 GitHub Actions(docker-publish.yml)만 빌드·push한다.
#   리포지토리를 새로 만든 뒤에는 비어 있으므로 워크플로를 한 번 수동 실행한다(outputs.tf의 app_image_publish_command).
# =============================================================================

locals {
  ecr_apps = toset(["web", "was"])
}

# ---------- 리포지토리: <env>-web, <env>-was ----------
resource "aws_ecr_repository" "this" {
  for_each = local.ecr_apps
  name     = "${var.env}-${each.key}"

  # 같은 태그로 다른 이미지를 덮어쓰지 못하게 한다.
  # GitOps는 매니페스트의 태그가 바뀌어야 배포가 일어나므로, 태그 = 이미지 내용이 항상 같아야 한다.
  image_tag_mutability = "IMMUTABLE"

  # push할 때마다 기본 취약점 스캔 (결과: 콘솔 또는 aws ecr describe-image-scan-findings)
  image_scanning_configuration {
    scan_on_push = true
  }

  # 이미지가 남아 있어도 terraform destroy로 리포지토리를 지운다(실습용).
  force_delete = true
}

# ---------- 수명 주기 정책: 오래된 이미지 자동 삭제 (저장 비용 절약) ----------
resource "aws_ecr_lifecycle_policy" "this" {
  for_each   = aws_ecr_repository.this
  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "태그 없는 이미지는 1일 뒤 삭제"
        selection    = { tagStatus = "untagged", countType = "sinceImagePushed", countUnit = "days", countNumber = 1 }
        action       = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "태그 있는 이미지는 최근 10개만 보관 (롤백용)"
        selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 10 }
        action       = { type = "expire" }
      },
    ]
  })
}
