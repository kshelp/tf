#!/usr/bin/env bash
# =============================================================================
# check-prereqs.sh — 5.6.4 실행 전 사전 준비를 점검한다 (읽기 전용, 아무것도 만들거나 바꾸지 않는다).
# -----------------------------------------------------------------------------
# 사용법 (ch05/5.6에서 실행)
#   scripts/check-prereqs.sh
#
# 점검 항목
#   1) 도구: terraform(>= 1.10), aws, docker(buildx), git / 선택: kubectl, jq
#   2) AWS 자격 증명 (aws sts get-caller-identity)
#   3) Docker 데몬 실행 여부
#   4) 키 페어: AWS에 key_name이 있는지, 로컬 ~/keys/<key_name>.pem이 있는지
#   5) terraform.tfvars: 파일, admin_cidr가 현재 공인 IP와 같은지, db_password
#   6) GitOps 저장소: gitops_repo_url의 gitops_repo_revision 브랜치에 접근 가능한지
#
# 환경 변수
#   AWS_REGION : ap-northeast-2(기본)
#   KEY_DIR    : ~/keys(기본). 키 페어 .pem 파일 위치
# 결과: 실패 항목이 있으면 종료 코드 1
# =============================================================================
set -uo pipefail

cd "$(dirname "$0")/.."   # ch05/5.6

REGION="${AWS_REGION:-ap-northeast-2}"
KEY_DIR="${KEY_DIR:-$HOME/keys}"
FAIL=0

ok()   { printf '  [OK]   %s\n' "$*"; }
warn() { printf '  [WARN] %s\n' "$*"; }
fail() { printf '  [FAIL] %s\n' "$*"; FAIL=1; }

# terraform.tfvars에서 값 읽기 (주석 제외, 없으면 기본값)
tfvar() {
  local name="$1" default="$2" v=""
  if [ -f terraform.tfvars ]; then
    v="$(sed -nE "s/^[[:space:]]*${name}[[:space:]]*=[[:space:]]*\"([^\"]*)\".*/\1/p" terraform.tfvars | tail -1)"
  fi
  printf '%s' "${v:-$default}"
}

# a >= b 이면 0 (버전 비교)
version_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }

echo "1) 도구"
for cmd in terraform aws docker git; do
  case "$cmd" in
    terraform) hint="brew install hashicorp/tap/terraform" ;;
    aws)       hint="brew install awscli" ;;
    docker)    hint="brew install --cask docker" ;;
    *)         hint="brew install $cmd" ;;
  esac
  if command -v "$cmd" >/dev/null 2>&1; then ok "$cmd: $(command -v "$cmd")"; else fail "$cmd 없음 ($hint)"; fi
done
if command -v terraform >/dev/null 2>&1; then
  tf_ver="$(terraform version | sed -nE '1s/^Terraform v([0-9.]+).*/\1/p')"
  if version_ge "$tf_ver" "1.10.0"; then ok "terraform $tf_ver (>= 1.10)"; else fail "terraform $tf_ver → 1.10 이상 필요"; fi
fi
if command -v docker >/dev/null 2>&1; then
  if docker buildx version >/dev/null 2>&1; then ok "docker buildx $(docker buildx version | awk '{print $2}')"; else fail "docker buildx 없음"; fi
fi
for cmd in kubectl jq; do
  if command -v "$cmd" >/dev/null 2>&1; then ok "$cmd (선택)"; else warn "$cmd 없음 (선택: brew install $cmd)"; fi
done

echo "2) AWS 자격 증명 (AWS_PROFILE=${AWS_PROFILE:-<default>}, 리전 $REGION)"
if arn="$(aws sts get-caller-identity --query Arn --output text 2>/dev/null)"; then
  ok "$arn"
  case "$arn" in
    *assumed-role/tf-deployer-*) warn "배포 역할로는 5.6을 apply할 수 없다(5.6.3 (8) 참고). 관리자 자격 증명을 쓴다." ;;
  esac
else
  fail "자격 증명 없음 또는 만료 (aws configure --profile <이름>, export AWS_PROFILE=<이름>)"
fi

echo "3) Docker 데몬"
if docker info >/dev/null 2>&1; then ok "실행 중"; else fail "Docker가 실행 중이 아님 (Docker Desktop 실행)"; fi

echo "4) 키 페어"
KEY_NAME="$(tfvar key_name mykey)"
if aws ec2 describe-key-pairs --region "$REGION" --key-names "$KEY_NAME" >/dev/null 2>&1; then
  ok "AWS 키 페어 $KEY_NAME ($REGION)"
else
  fail "AWS에 키 페어 $KEY_NAME 없음 ($REGION) → README 5.6.4 (1) ④ 참고"
fi
if [ -f "$KEY_DIR/$KEY_NAME.pem" ]; then ok "로컬 $KEY_DIR/$KEY_NAME.pem"; else warn "로컬 $KEY_DIR/$KEY_NAME.pem 없음 (bastion SSH 접속에 필요)"; fi

echo "5) terraform.tfvars"
if [ -f terraform.tfvars ]; then
  ok "terraform.tfvars 있음"
  ADMIN_CIDR="$(tfvar admin_cidr "")"
  MY_IP="$(curl -s --max-time 5 https://checkip.amazonaws.com | tr -d '[:space:]')"
  if [ -z "$ADMIN_CIDR" ]; then
    fail "admin_cidr 미지정"
  elif [ -n "$MY_IP" ] && [ "$ADMIN_CIDR" != "$MY_IP/32" ]; then
    warn "admin_cidr=$ADMIN_CIDR, 현재 공인 IP=$MY_IP/32 (다르면 EKS API·bastion 접속 불가)"
  else
    ok "admin_cidr=$ADMIN_CIDR"
  fi
  if [ -n "$(tfvar db_password "")" ] || [ -n "${TF_VAR_db_password:-}" ]; then ok "db_password 지정됨"; else fail "db_password 미지정"; fi
else
  fail "terraform.tfvars 없음 (cp terraform.tfvars.example terraform.tfvars)"
fi

echo "6) GitOps 저장소"
REPO_URL="$(tfvar gitops_repo_url https://github.com/kshelp/tf.git)"
REPO_REV="$(tfvar gitops_repo_revision main)"
REPO_PATH="$(tfvar gitops_repo_path ch05/5.6/gitops)"
if GIT_TERMINAL_PROMPT=0 git ls-remote --exit-code "$REPO_URL" "$REPO_REV" >/dev/null 2>&1; then
  ok "${REPO_URL} (${REPO_REV}) 접근 가능 — 경로 ${REPO_PATH}에 kustomization.yaml이 push되어 있는지 확인"
else
  fail "$REPO_URL ($REPO_REV)에 인증 없이 접근 불가 (비공개 저장소면 README 'GitOps 주의할 점' 참고)"
fi

echo
if [ "$FAIL" -eq 0 ]; then echo "사전 준비 완료"; else echo "실패 항목을 해결한 뒤 다시 실행한다"; fi
exit "$FAIL"
