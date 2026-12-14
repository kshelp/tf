# =============================================================================
# outputs.tf — 출력 값
# -----------------------------------------------------------------------------
# apply가 끝나면 화면에 출력되고, 이후에도 다음 명령으로 다시 볼 수 있다.
#   terraform output                    # 전체
#   terraform output -raw web_url       # 따옴표 없이 값만 (스크립트에서 사용)
#   terraform output -json              # JSON 형식
# =============================================================================

# ---------- 네트워크 ----------
output "vpc_id" {
  value = aws_vpc.mynet.id
}

# 관리자 PC에서 접속: ssh -i mykey.pem ec2-user@<bastion_public_ip>
output "bastion_public_ip" {
  value = aws_instance.bastion.public_ip
}

# 맵은 키 순서가 보장되지 않으므로 sort(keys(...))로 이름순 정렬해 항상 같은 순서의 목록을 출력한다.
output "public_subnet_ids" {
  value = [for k in sort(keys(local.public_subnets)) : aws_subnet.this[k].id]
}

output "private_subnet_ids" {
  value = [for k in sort(keys(local.private_subnets)) : aws_subnet.this[k].id]
}

# 보안 그룹 ID 모음 (cluster = EKS가 자동 생성한 클러스터 보안 그룹)
output "security_group_ids" {
  value = {
    bastion = aws_security_group.bastion.id
    web_lb  = aws_security_group.web_lb.id
    web     = aws_security_group.web.id
    was_lb  = aws_security_group.was_lb.id
    was     = aws_security_group.was.id
    mysql   = aws_security_group.mysql.id
    redis   = aws_security_group.redis.id
    cluster = local.cluster_sg_id
  }
}

# ---------- EKS ----------
output "cluster_name" {
  value = aws_eks_cluster.this.name
}

# 출력된 명령을 그대로 실행하면 ~/.kube/config에 클러스터 접속 정보가 추가된다.
# 이후 kubectl get nodes, kubectl get pods -o wide 등으로 확인한다.
output "kubeconfig_command" {
  description = "실습 PC에서 kubectl을 설정하는 명령"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${aws_eks_cluster.this.name}"
}

# { web = "eks-web-xxxx", was = "eks-was-xxxx" } 형태
output "node_groups" {
  description = "노드 그룹별 오토 스케일링 그룹 (5.4의 web1·web2, was1·was2 대신)"
  value       = { for k, v in aws_eks_node_group.this : k => v.resources[0].autoscaling_groups[0].name }
}

# ---------- 로드 밸런서 / 데이터 ----------
# 브라우저로 열어 서비스 동작을 확인한다. 대상 그룹이 healthy가 될 때까지 몇 분 걸릴 수 있다.
output "web_url" {
  description = "브라우저 접속 주소"
  value       = "http://${aws_lb.web.dns_name}"
}

output "web_lb_dns_name" {
  description = "외부 ALB 주소 (브라우저 접속, 외부 DNS www CNAME 값)"
  value       = aws_lb.web.dns_name
}

output "was_lb_dns_name" {
  description = "내부 NLB 주소 (was.cloud.local)"
  value       = aws_lb.was.dns_name
}

# 실제 AWS 엔드포인트. 애플리케이션은 이 값 대신 internal_dns의 고정 이름을 사용한다.
output "rds_endpoint" {
  value = aws_db_instance.mysql.address
}

output "redis_endpoint" {
  value = aws_elasticache_replication_group.redis.primary_endpoint_address
}

# Route 53 프라이빗 영역에 등록된 내부 도메인 이름 (VPC 안에서만 조회 가능)
output "internal_dns" {
  value = {
    db    = aws_route53_record.db.fqdn
    redis = aws_route53_record.redis.fqdn
    was   = aws_route53_record.was.fqdn
  }
}

# ---------- Argo CD ----------
# 실습 PC(또는 bastion)에서 kubeconfig_command를 먼저 실행한 뒤 사용한다.
output "argocd_port_forward_command" {
  description = "Argo CD UI 접속: 실행 후 https://localhost:8080 (자체 서명 인증서 경고는 무시), 사용자 admin"
  value       = "kubectl -n ${local.argocd_namespace} port-forward svc/argocd-server 8080:443"
}

output "argocd_admin_password_command" {
  description = "Argo CD 초기 admin 암호 확인"
  value       = "kubectl -n ${local.argocd_namespace} get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo"
}

output "gitops_app" {
  description = "Argo CD Application (web·was 앱을 Git에서 동기화)"
  value = {
    name     = var.gitops_app_name
    repo     = var.gitops_repo_url
    revision = var.gitops_repo_revision
    path     = var.gitops_repo_path
    status   = "kubectl -n ${local.argocd_namespace} get application ${var.gitops_app_name}"
  }
}

# ---------- 모니터링 (monitoring.tf) ----------
output "grafana_port_forward_command" {
  description = "Grafana 접속: 실행 후 http://localhost:3000, 사용자 admin"
  value       = "kubectl -n ${local.monitoring_namespace} port-forward svc/${helm_release.monitoring.name}-grafana 3000:80"
}

output "grafana_admin_password_command" {
  description = "Grafana admin 암호 확인"
  value       = "kubectl -n ${local.monitoring_namespace} get secret ${helm_release.monitoring.name}-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo"
}

output "prometheus_port_forward_command" {
  description = "Prometheus 접속: 실행 후 http://localhost:9090/targets 에서 수집 대상 확인"
  value       = "kubectl -n ${local.monitoring_namespace} port-forward svc/${helm_release.monitoring.name}-kube-prometheus-prometheus 9090:9090"
}

# ---------- ECR ----------
output "ecr_repository_urls" {
  description = "web·was 이미지 리포지토리 (태그는 tf-apps의 gitops/<앱>.yaml 기준)"
  value       = { for app, repo in aws_ecr_repository.this : app => repo.repository_url }
}

output "app_image_publish_command" {
  description = "ECR을 새로 만든 뒤 한 번 실행: tf-apps의 GitHub Actions로 web·was 이미지를 빌드·push (gh CLI 로그인 필요)"
  value       = "gh workflow run docker-publish.yml --repo ${trimsuffix(trimprefix(var.gitops_repo_url, "https://github.com/"), ".git")} --ref ${var.gitops_repo_revision}"
}

# ---------- 배포 사용자·역할 (deployers.tf) ----------
# deployers_env가 아닌 환경(워크스페이스)에서는 null 또는 빈 값이다.
output "state_bucket" {
  description = "환경별 State를 저장할 S3 버킷 (S3 백엔드로 옮길 때 사용)"
  value       = one(aws_s3_bucket.state[*].bucket)
}

output "deployers" {
  description = "환경별 사용자·배포 역할·권한 경계"
  value = {
    for env, cfg in local.deployers : env => {
      user        = aws_iam_user.this[env].name
      role_arn    = aws_iam_role.deployer[env].arn
      boundary    = aws_iam_policy.boundary[env].arn
      require_mfa = cfg.require_mfa
      admin       = cfg.admin
      state_key   = "${var.state_key_prefix}/${env}/terraform.tfstate"
    }
  }
}

output "aws_config" {
  # 사용자 이름이 환경 이름과 같을 수 있으므로(dev 등) 역할 프로필은 <env>-deployer로 둔다.
  # 같은 이름이면 source_profile이 자기 자신을 가리켜 순환 참조 오류가 난다.
  description = "~/.aws/config에 추가할 배포 역할 프로필(<env>-deployer). 사용자 프로필(dev 등)의 액세스 키는 ~/.aws/credentials에 둔다"
  value = join("\n", [
    for env, cfg in local.deployers : join("\n", compact([
      "[profile ${env}-deployer]",
      "role_arn         = ${aws_iam_role.deployer[env].arn}",
      "source_profile   = ${aws_iam_user.this[env].name}",
      "region           = ${var.region}",
      "duration_seconds = ${var.max_session_duration}",
      cfg.require_mfa ? "mfa_serial       = arn:${local.partition}:iam::${local.account_id}:mfa/<MFA 장치 이름>" : "",
      "",
    ]))
  ])
}

output "account_id" {
  description = "IAM 사용자가 속한 AWS 계정 ID (콘솔 로그인 화면의 '계정 ID')"
  value       = local.account_id
}

output "console_signin_url" {
  description = "IAM 사용자 콘솔 로그인 주소"
  value       = "https://${local.account_id}.signin.aws.amazon.com/console"
}

output "console_switch_role_urls" {
  description = "로그인 후 배포 역할로 전환하는 주소"
  value = {
    for env in keys(local.deployers) : env =>
    "https://signin.aws.amazon.com/switchrole?account=${local.account_id}&roleName=${aws_iam_role.deployer[env].name}&displayName=${env}"
  }
}

output "initial_passwords" {
  description = "사용자별 초기 암호 (첫 로그인 때 변경해야 함). 확인: terraform output -json initial_passwords"
  value       = { for k, v in aws_iam_user_login_profile.this : v.user => v.password }
  sensitive   = true
}

# ---------- GitHub Actions ECR push 역할 (github_actions.tf) ----------
output "github_actions_role_arn" {
  description = "GitHub Secret AWS_ROLE_ARN에 등록할 값"
  value       = one(aws_iam_role.github_actions_ecr[*].arn)
}

output "github_actions_secret_command" {
  description = "Secret AWS_ROLE_ARN 등록 명령 (gh CLI 로그인 필요)"
  value       = local.create_github_actions ? "gh secret set AWS_ROLE_ARN --repo ${local.github_repository} --body \"$(terraform output -raw github_actions_role_arn)\"" : null
}
