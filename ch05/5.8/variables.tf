# =============================================================================
# variables.tf — 입력 변수 정의
# -----------------------------------------------------------------------------
# 값을 바꾸는 방법(우선순위 낮음 → 높음)
#   1) 아래 default 값
#   2) terraform.tfvars (자동으로 읽힘, terraform.tfvars.example 참고)
#   3) *.auto.tfvars
#   4) -var-file=xxx.tfvars, -var 'name=value' 명령행 인자
# default가 없는 변수(db_password)는 반드시 위 방법 중 하나로 값을 지정해야 한다.
# =============================================================================

# ---------- 환경 ----------
variable "env" {
  type        = string
  description = "배포 환경. 계정 안에서 고유해야 하는 리소스 이름의 접두사와 Environment 태그로 쓰인다"
  default     = "dev"

  # 입력값 검증: dev/stg/prod 이외의 값이면 plan 단계에서 바로 오류를 낸다.
  validation {
    condition     = contains(["dev", "stg", "prod"], var.env)
    error_message = "env는 dev, stg, prod 중 하나여야 합니다."
  }
}

# 모든 리소스를 만들 AWS 리전 (서울)
variable "region" {
  type    = string
  default = "ap-northeast-2"
}

# 서브넷 이름의 접미사(a, b)를 실제 가용 영역에 매핑한다.
# network.tf의 서브넷, NAT 게이트웨이, 프라이빗 라우팅 테이블이 이 맵을 for_each로 사용한다.
# 키 "b"가 ap-northeast-2c에 매핑되는 점에 주의(학습자료 구성도와 동일하게 2a·2c 사용).
variable "azs" {
  type        = map(string)
  description = "서브넷 접미사(a, b)와 가용 영역 매핑"
  default = {
    a = "ap-northeast-2a"
    b = "ap-northeast-2c"
  }
}

# VPC 전체 주소 범위. 서브넷 CIDR(network.tf)은 이 범위 안에 있어야 한다.
# security.tf의 was-sg 인바운드 규칙에서도 "VPC 내부에서 온 트래픽"을 표현하는 데 쓰인다.
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

# EC2 키 페어는 Terraform이 만들지 않는다. 콘솔이나 CLI로 미리 생성해 둔 이름을 넣는다.
variable "key_name" {
  type        = string
  description = "bastion과 EKS 노드 접속용 키 페어 이름 (콘솔에서 미리 생성)"
  default     = "mykey"
}

# 관리자(실습 PC) 접근 허용 범위. 기본값 0.0.0.0/0은 전 세계에서 SSH·EKS API 접근이 가능하므로
# 실제로는 terraform.tfvars에서 "내 공인 IP/32"로 좁히는 것이 좋다.
variable "admin_cidr" {
  type        = string
  description = "Bastion SSH와 EKS API(퍼블릭 엔드포인트) 접속을 허용할 CIDR. 실습 PC의 공인 IP/32로 좁히는 것을 권장"
  default     = "0.0.0.0/0"
}

variable "instance_type" {
  type        = string
  description = "bastion 인스턴스 유형"
  default     = "t3.micro"
}

# ---------- EKS ----------
variable "cluster_name" {
  type        = string
  description = "클러스터 이름. 실제 이름은 <env>-<cluster_name> (예: dev-myeks)"
  default     = "myeks"
}

# EKS가 지원하는 버전만 지정할 수 있다. bastion.tf에서 같은 버전의 kubectl을 내려받는 데도 쓰인다.
variable "cluster_version" {
  type        = string
  description = "EKS 쿠버네티스 버전 (aws eks describe-cluster-versions로 확인)"
  default     = "1.37"
}

# VPC CNI는 노드 ENI의 보조 IP를 파드에 할당하므로, 인스턴스 유형에 따라 노드당 최대 파드 수가 정해진다.
# (t3.medium은 노드당 17개)
variable "node_instance_type" {
  type        = string
  description = "노드 유형. t3.micro는 노드당 파드 4개까지라 시스템 파드만으로 가득 차므로 t3.medium 이상"
  default     = "t3.medium"
}

# 노드 그룹 정의 맵. eks.tf의 시작 템플릿·노드 그룹이 이 맵을 for_each로 돌며 그룹마다 하나씩 만든다.
#   키(web, was) : 노드 그룹 이름 + 노드 레이블 tier 값 + 보안 그룹 선택 키(eks.tf local.node_tier_sg)
#   subnets      : 노드를 배치할 서브넷 이름 목록(network.tf local.subnets의 키)
#   size         : 노드 수(desired = min = max 로 고정)
variable "node_groups" {
  type = map(object({
    subnets = list(string)
    size    = number
  }))
  description = "노드 그룹 정의. 5.4의 web1·web2 → web, was1·was2 → was. 키는 노드 레이블 tier 값으로도 쓰인다"
  default = {
    web = { subnets = ["web-subnet-a", "web-subnet-b"], size = 2 }
    was = { subnets = ["was-subnet-a", "was-subnet-b"], size = 2 }
  }
}

# 서비스(NodePort) 포트: 로드 밸런서 대상 그룹이 노드의 이 포트로 보낸다.
# 쿠버네티스 NodePort 허용 범위(기본 30000~32767) 안의 값이어야 한다.
# 같은 값이 security.tf(인바운드 규칙), web_lb.tf/was_lb.tf(대상 그룹 포트)에 쓰이고,
# argocd.tf가 Argo CD Application의 kustomize 패치로 tf-apps gitops/의 Service nodePort를 이 값으로 덮어쓴다.
variable "web_node_port" {
  type    = number
  default = 30080 # ALB(web-tg) → web 노드 :30080 → NGINX 파드 :80
}

variable "was_node_port" {
  type    = number
  default = 30500 # NLB(was-tg) → was 노드 :30500 → Flask 파드 :5000
}

# ---------- 애플리케이션 ----------
# WAS(Flask) 소스 저장소·커밋, 컨테이너 이미지 등 앱 설정은 tf-apps 저장소에서 관리한다(Argo CD).

# db_init.tf의 db-init Job이 이 암호로 MySQL 사용자 frodo를 만든다.
# sensitive = true 이면 plan/apply 출력에 값이 (sensitive value)로 가려진다(State에는 평문으로 저장됨).
variable "app_db_password" {
  type        = string
  description = "애플리케이션 DB 사용자 frodo의 암호. mywas2의 app.py에 하드코딩된 값과 같아야 한다"
  default     = "Frodo5020!!"
  sensitive   = true
}

# ---------- RDS / ElastiCache ----------
variable "db_instance_class" {
  type    = string
  default = "db.t3.micro"
}

# RDS 마스터 사용자 이름. db-init Job도 이 사용자로 접속해 DB·사용자를 만든다.
variable "db_username" {
  type    = string
  default = "root"
}

# default가 없으므로 반드시 terraform.tfvars 등으로 지정해야 한다(없으면 plan 시 입력을 요구함).
variable "db_password" {
  type        = string
  description = "RDS 마스터 암호 (8자 이상). terraform.tfvars에 지정한다"
  sensitive   = true
}

# 다중 AZ는 대기 인스턴스 비용이 추가로 든다. 실습 비용을 줄이려면 false.
variable "db_multi_az" {
  type        = bool
  description = "true면 db-subnet-b에 대기(standby) 인스턴스를 둔다(구성도와 동일). 비용을 줄이려면 false"
  default     = true
}

variable "redis_node_type" {
  type    = string
  default = "cache.t3.micro"
}

# ---------- Argo CD (GitOps) ----------
# argocd.tf 참고. 구성도: images/architecture-eks-argocd.png

# https://artifacthub.io/packages/helm/argo/argo-cd 에서 버전 확인
variable "argocd_chart_version" {
  type        = string
  description = "argo-cd Helm 차트 버전 (10.11.7 = Argo CD v3.5.7)"
  default     = "10.11.7"
}

variable "argocd_apps_chart_version" {
  type        = string
  description = "argocd-apps Helm 차트 버전 (Application 생성용)"
  default     = "2.0.7"
}

variable "argocd_reconciliation_seconds" {
  type        = number
  description = "Argo CD가 Git 저장소 변경을 확인하는 주기(초)"
  default     = 120
}

# Argo CD가 web·was 앱을 가져오는 Git 저장소(tf-apps). 앱 매니페스트와 이미지 소스는 이 저장소에서만 관리한다.
# 공개 저장소가 아니면 Argo CD에 저장소 자격 증명을 따로 등록해야 한다(README 참고).
variable "gitops_repo_url" {
  type        = string
  description = "앱 매니페스트(gitops/)가 있는 Git 저장소 HTTPS 주소. 예: https://github.com/<계정>/<저장소>.git"
  default     = "https://github.com/kshelp/tf-apps.git"

  validation {
    condition     = startswith(var.gitops_repo_url, "https://")
    error_message = "gitops_repo_url은 https:// 로 시작하는 Git 저장소 주소여야 합니다."
  }
}

variable "gitops_repo_revision" {
  type        = string
  description = "동기화할 브랜치·태그·커밋"
  default     = "main"
}

variable "gitops_repo_path" {
  type        = string
  description = "저장소 안 매니페스트 디렉터리 (kustomization.yaml 위치)"
  default     = "gitops"
}

variable "gitops_app_name" {
  type        = string
  description = "Argo CD Application 이름"
  default     = "web-was"
}

# ---------- 모니터링 (monitoring.tf) ----------
# https://artifacthub.io/packages/helm/prometheus-community/kube-prometheus-stack 에서 버전 확인
variable "monitoring_chart_version" {
  type        = string
  description = "kube-prometheus-stack Helm 차트 버전 (94.4.1 = Prometheus Operator v0.95.2)"
  default     = "94.4.1"
}

variable "prometheus_retention" {
  type        = string
  description = "Prometheus 메트릭 보관 기간 (예: 12h, 2d)"
  default     = "2d"
}

# ---------- 배포 사용자·역할 (deployers.tf) ----------
# 계정 전체 리소스(사용자, 배포 역할, 권한 경계, State 버킷)를 만들 환경(워크스페이스).
# var.env가 이 값과 같을 때만 만든다. null이면 만들지 않는다.
variable "deployers_env" {
  type        = string
  description = "배포 사용자·역할·State 버킷을 관리할 환경. 이 환경(워크스페이스)에서만 만든다. null이면 만들지 않는다"
  default     = "dev"
  nullable    = true
}

variable "environments" {
  type = map(object({
    user        = string
    require_mfa = optional(bool, false)
    admin       = optional(bool, false) # true면 사용자에게 AdministratorAccess를 직접 붙인다
  }))
  description = "환경 => 배포 사용자. 사용자는 자기 환경의 배포 역할 tf-deployer-<env>만 맡을(AssumeRole) 수 있다(admin = true면 계정 전체 관리자)"
  default = {
    dev  = { user = "dev", admin = true }
    stg  = { user = "stg" }
    prod = { user = "prod" }
  }
  validation {
    condition     = alltrue([for k in keys(var.environments) : can(regex("^[a-z0-9]+$", k))])
    error_message = "환경 이름은 영문 소문자와 숫자만 쓴다(리소스 이름 접두사로 쓰인다)."
  }
}

variable "state_bucket_name" {
  type        = string
  description = "Terraform State 버킷 이름. null이면 tfstate-<계정 ID>-<리전>"
  default     = null
}

variable "state_key_prefix" {
  type        = string
  description = "State 객체 경로 접두사. 환경별 키는 <접두사>/<env>/terraform.tfstate (배포 역할이 접근할 수 있는 범위)"
  default     = "ch05/5.8"
}

variable "max_session_duration" {
  type        = number
  description = "배포 역할 세션 최대 시간(초). EKS 생성·삭제가 오래 걸리므로 1시간보다 길게 둔다"
  default     = 14400
}

variable "console_access" {
  type        = bool
  description = "true면 사용자에게 콘솔 로그인 암호(초기 암호, 첫 로그인 시 변경)를 만든다. 실습용: 초기 암호가 State에 평문으로 남는다"
  default     = true
}

# ---------- GitHub Actions ECR push 역할 (github_actions.tf) ----------
# deployers_env 워크스페이스에서만 만든다. 저장소는 gitops_repo_url에서 가져온다.
variable "github_actions_ecr" {
  type        = bool
  description = "true면 GitHub Actions가 OIDC로 맡아 ECR에 push하는 IAM 역할을 만든다"
  default     = true
}

# 기본값 없음: 계정 상태에 따라 직접 고르게 한다. 확인: aws iam list-open-id-connect-providers
variable "github_create_oidc_provider" {
  type        = bool
  description = "GitHub OIDC 공급자를 새로 만들지 여부. 계정에 이미 있으면 false (계정당 하나만 만들 수 있다)"
}

# 값 확인: curl -s https://api.github.com/repos/<owner>/<repo>/actions/oidc/customization/sub 의 sub_claim_prefix
variable "github_sub_claim_prefix" {
  type        = string
  description = "OIDC sub 클레임 접두어 (immutable subject 형식, 예: repo:<owner>@<owner_id>/<repo>@<repo_id>). 빈 문자열이면 기존 형식 repo:<owner>/<repo>만 허용"
  default     = ""
}

variable "github_branch" {
  type        = string
  description = "역할을 맡을 수 있는 브랜치. push·workflow_dispatch 모두 이 브랜치에서 실행되어야 한다"
  default     = "main"
}

# 바꾸면 역할을 새로 만들고 ARN도 바뀐다 → GitHub Secret AWS_ROLE_ARN도 다시 등록
variable "github_actions_role_name" {
  type        = string
  description = "IAM 역할 이름. null이면 github-actions-<저장소 이름>-ecr"
  default     = null
}
