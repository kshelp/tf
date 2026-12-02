# Terraform 및 프로바이더 버전 제약
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws" # Terraform Registry의 공식 AWS 프로바이더
      version = "~> 6.0"        # 6.x 버전만 허용 (7.0 미만)
    }
  }
  required_version = ">= 1.6" # Terraform CLI 최소 버전
}

# AWS 프로바이더 설정: 서울 리전 사용
provider "aws" {
  region = "ap-northeast-2"
}

# 데이터 소스: 최신 Amazon Linux 2023 AMI를 조회한다.
# AMI ID는 리전마다 다르고 주기적으로 갱신되므로 하드코딩하지 않고 조회해서 사용한다.
data "aws_ami" "al2023" {
  most_recent = true       # 조건에 맞는 AMI 중 가장 최신 것 선택
  owners      = ["amazon"] # Amazon이 공식 배포한 AMI만 대상 (신뢰할 수 없는 AMI 배제)

  # AMI 이름 패턴으로 필터링: AL2023, x86_64 아키텍처
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# EC2 인스턴스: 워크스페이스에 따라 생성 개수를 다르게 한다.
resource "aws_instance" "web" {
  # terraform.workspace: 현재 선택된 워크스페이스 이름
  # default 워크스페이스면 3대, 그 외(예: dev, prod)면 1대 생성
  count = terraform.workspace == "default" ? 3 : 1

  ami           = data.aws_ami.al2023.id # 위 데이터 소스에서 조회한 AMI ID 참조
  instance_type = "t3.micro"

  tags = {
    # 예: HelloWorld-default-1, HelloWorld-dev-1
    # count.index는 0부터 시작하므로 +1 해서 1부터 번호를 붙인다.
    Name = "HelloWorld-${terraform.workspace}-${count.index + 1}"
  }
}

# 워크스페이스 실습 흐름
#   terraform workspace list          # 워크스페이스 목록 (* 표시가 현재 선택)
#   terraform apply                   # default → 인스턴스 3대
#   terraform workspace new dev       # dev 워크스페이스 생성 및 전환
#   terraform apply                   # dev → 인스턴스 1대 (default와 별개의 State)
#   terraform workspace select default
#
# 워크스페이스별 State 저장 위치 (local 백엔드 기준)
#   default : ./terraform.tfstate
#   그 외   : ./terraform.tfstate.d/<워크스페이스 이름>/terraform.tfstate
#
# 실습 후 각 워크스페이스에서 terraform destroy로 EC2를 반드시 삭제할 것 (비용 발생)
