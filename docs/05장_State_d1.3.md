

**terraform apply**

# 05장 State

- 테라폼은 Stateful(상태가 있는) 애플리케이션이다.
  - 프로비저닝 결과에 따른 State(상태)를 저장하고 프로비저닝한 모든 내용을 저장된 상태로 추적한다.
  - 로컬 실행 환경에서는 terraform.tfstate 파일에 JSON 형태로 저장되고, 팀이나 조직에서의 공동 관리를 위해서는 원격 저장소에 저장해 공유하는 방식을 활용한다.

## 5.1 State의 목적과 의미

- State의 역할
  - State에는 테라폼 구성과 실제를 동기화하고 각 리소스에 고유한 아이디(리소스 주소)로 맵핑
  - 리소스 종속성과 같은 메타데이터를 저장하고 추적
  - 테라폼 구성으로 프로비저닝된 결과를 캐싱하는 역할을 수행

```
# 1. State 동작 확인을 위한 테라폼 구성 예제와 사용된 random 프로바이더 
> cd ch05/5.1
> cat main.tf 
# random_password 리소스를 선언하고, 리소스 이름을 password로 지정
resource "random_password" "password" {

    # 생성할 비밀번호의 길이를 16자리로 설정
    length = 16

    # 특수문자를 비밀번호에 포함하도록 설정
    # true: 특수문자 포함, false: 특수문자 제외
    special = true

    # 비밀번호 생성 시 사용할 특수문자 목록을 지정
    # 지정된 문자만 특수문자로 사용
    override_special = "!#$%&*()-_=+[]{}<>?/"

}

> terraform init
> terraform apply

# 2. 생성된 terraform.tfstate를 확인해본다.
# 테라폼에서는 이 JSON 형태로 작성된 State를 통해 속성과 인수를 읽고 확인할 수 있다.
> cat terraform.tfstate 
{
  "version": 4,
  "terraform_version": "1.12.2",
  "serial": 1,
  "lineage": "d51717f2-a706-2d14-8480-8b0217a03e34",
  "outputs": {},
  "resources": [
    {
      "mode": "managed",
      "type": "random_password",
      "name": "password",
      "provider": "provider[\"registry.terraform.io/hashicorp/random\"]",
      "instances": [
        {
          "schema_version": 3,
          "attributes": {
            "bcrypt_hash": "$2a$10$vpmOq07o1IiMXsowJal8d.ytOOrj4hhKtJlEfDQzY0jStXu41Rckm",
            "id": "none",
            "keepers": null,
            "length": 16,
            "lower": true,
            "min_lower": 0,
            "min_numeric": 0,
            "min_special": 0,
            "min_upper": 0,
            "number": true,
            "numeric": true,
            "override_special": "!#$%\u0026*()-_=+[]{}\u003c\u003e?/",
            "result": "t\u003csk\u0026eZb?KFI\u003e5Dj",
            "special": true,
            "upper": true
          },
          "sensitive_attributes": [
            [
              {
                "type": "get_attr",
                "value": "bcrypt_hash"
              }
            ],
            [
              {
                "type": "get_attr",
                "value": "result"
              }
            ]
          ],
          "identity_schema_version": 0
        }
      ]
    }
  ],
  "check_results": null
}
```

## 5.2 State 동기화

- 테라폼 구성과 State 흐름
  - 이 그림은 terraform plan과 terraform apply를 실행할 때 코드(.tf), State(.tfstate), 실제 인프라 세 가지가 어떻게 비교되고 바뀌는지 보여 준다.
  - ① State와 비교
    - Plan은 *.tf 코드와 State 파일을 읽어서 둘을 비교한다.
    - 코드에는 있는데 State에 없으면 새로 만들 리소스이다.
    - 둘 다 있지만 속성이 다르면 변경할 리소스이다.
    - State에는 있는데 코드에서 빠졌으면 삭제할 리소스이다.
  - ② Refresh
    - Plan은 State 기록만 믿지 않고 실제 인프라를 조회해서 State를 최신 상태로 맞춘다. 예) 누군가 AWS 콘솔에서 EC2 태그를 직접 바꿨다면 refresh 단계에서 이 차이(drift)를 찾아낸다.
    - refresh 없이 실행하려면 terraform plan -refresh=false를 쓴다. 그림에는 ①, ② 순서로 번호가 붙어 있지만, 실제로는 Refresh를 먼저 해서 State를 최신화한 뒤 코드와 비교한다. 두 작업을 합쳐 "Plan 단계"라고 보면 된다.
  - ③ 실행 계획 만들기
    - 비교 결과를 바탕으로 리소스마다 할 작업을 정한다.
    - Apply는 ③의 계획대로 클라우드 API를 호출해서 리소스를 만들거나 수정하거나 삭제한다.
  - ④ State 저장
    - Apply가 끝나면 그 결과(리소스 ID, IP, ARN 등)를 State 파일에 기록한다. 다음에 plan을 실행할 때는 이 State가 다시 ①의 비교 기준이 된다.

![](images/ch05/image1.png)

## 5.3 워크스페이스

- State를 관리하는 논리적인 가상 공간을 워크스페이스라고 한다.
  - 다중 환경으로 프로비저닝할 워크플로를 단일 테라폼으로 구성한다.

![](images/ch05/image2.png)

```
> cd ../5.3
> terraform workspace list
* default

> terraform workspace new dev
Created and switched to workspace "dev"!

You're now on a new, empty workspace. Workspaces isolate their state,
so if you run "terraform plan" Terraform will not see any existing state
for this configuration.

> terraform workspace show
dev

> cat 5-3.tf 
# Terraform 및 Provider 설정
terraform {
  # 사용할 Provider를 정의
  required_providers {
    aws = {
      # AWS Provider의 공식 소스 지정
      source = "hashicorp/aws"

      # AWS Provider 버전 지정
      # ~> 6.0은 6.x 버전 중 허용되는 업데이트를 사용한다는 의미
      version = "~> 6.0"
    }
  }

  # Terraform CLI 최소 버전 지정
  # Terraform 1.6 이상에서 실행 가능
  required_version = ">= 1.6"
}

# AWS Provider 설정
provider "aws" {
  # AWS 리소스를 생성할 리전 지정
  # ap-northeast-2는 서울 리전
  region = "ap-northeast-2"
}

# AWS AMI 정보를 조회하는 Data Source
data "aws_ami" "al2023" {

  # 조건에 맞는 AMI 중 가장 최근에 생성된 AMI 선택
  most_recent = true

  # AMI(Amazon Machine Image) 소유자가 Amazon인 이미지로 제한
  owners = ["amazon"]

  # AMI 검색 조건 설정
  filter {
    # 검색할 AMI의 이름 속성 지정
    name = "name"

    # Amazon Linux 2023 AMI 중
    # al2023-ami-2023.*-x86_64 패턴과 일치하는 이미지 검색
    # *는 임의의 문자열을 의미
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# AWS EC2 인스턴스 생성
resource "aws_instance" "web" {

  # Terraform Workspace에 따라 EC2 생성 개수 결정
  # default Workspace에서는 3대 생성
  # 그 외 Workspace에서는 1대 생성
  count = terraform.workspace == "default" ? 3 : 1

  # 위에서 조회한 Amazon Linux 2023 AMI의 ID 사용
  ami = data.aws_ami.al2023.id

  # EC2 인스턴스 유형 지정
  # t3.micro 인스턴스 생성
  instance_type = "t3.micro"

  # EC2 인스턴스에 태그 설정
  tags = {
    # 인스턴스 이름 지정
    # terraform.workspace: 현재 Workspace 이름
    # count.index: 생성되는 인스턴스의 인덱스 (0부터 시작)
    # count.index + 1: 인스턴스 번호를 1부터 시작하도록 설정
    #
    # 예: default Workspace
    # HelloWorld-default-1
    # HelloWorld-default-2
    # HelloWorld-default-3
    #
    # 예: dev Workspace
    # HelloWorld-dev-1
    Name = "HelloWorld-${terraform.workspace}-${count.index + 1}"
  }
}

> terraform workspace show
dev

> terraform init

> terraform plan
...(생략)...
      + subnet_id                            = (known after apply)
      + tags                                 = {
          + "Name" = "HelloWorld-dev-1"
        }
      + tags_all                             = {
          + "Name" = "HelloWorld-dev-1"
        }
      + tenancy                              = (known after apply)
      + user_data                            = (known after apply)
      + user_data_base64                     = (known after apply)
      + user_data_replace_on_change          = false
      + vpc_security_group_ids               = (known after apply)

      + capacity_reservation_specification (known after apply)

      + cpu_options (known after apply)

      + ebs_block_device (known after apply)

      + enclave_options (known after apply)

      + ephemeral_block_device (known after apply)

      + maintenance_options (known after apply)

      + metadata_options (known after apply)

      + network_interface (known after apply)

      + private_dns_name_options (known after apply)

      + root_block_device (known after apply)
    }

Plan: 1 to add, 0 to change, 0 to destroy.

# 3. Plan과 Apply 단계에서 특정 워크스페이스의 State를 지정할 수 있다.
# default 워크스페이스로 전환한다.
> terraform workspace select default
Switched to workspace "default".

> terraform plan
...(생략)...
      + subnet_id                            = (known after apply)
      + tags                                 = {
          + "Name" = "HelloWorld-default-3"
        }
      + tags_all                             = {
          + "Name" = "HelloWorld-default-3"
        }
      + tenancy                              = (known after apply)
      + user_data                            = (known after apply)
      + user_data_base64                     = (known after apply)
      + user_data_replace_on_change          = false
      + vpc_security_group_ids               = (known after apply)

      + capacity_reservation_specification (known after apply)

      + cpu_options (known after apply)

      + ebs_block_device (known after apply)

      + enclave_options (known after apply)

      + ephemeral_block_device (known after apply)

      + maintenance_options (known after apply)

      + metadata_options (known after apply)

      + network_interface (known after apply)

      + private_dns_name_options (known after apply)

      + root_block_device (known after apply)
    }

Plan: 3 to add, 0 to change, 0 to destroy.

───────────────────────────────────────────────────────────────────────────────────────────────────

Note: You didn't use the -out option to save this plan, so Terraform can't guarantee to take
exactly these actions if you run "terraform apply" now.

> terraform apply
...
  Enter a value: yes

aws_instance.web[0]: Creating...
aws_instance.web[0]: Still creating... [00m10s elapsed]
aws_instance.web[0]: Creation complete after 13s [id=i-0da9f682fbd4cff40]

Apply complete! Resources: 1 added, 0 changed, 0 destroyed

> terraform destroy
...
  Enter a value: yes

aws_instance.web[0]: Destroying... [id=i-0da9f682fbd4cff40]
aws_instance.web[0]: Still destroying... [id=i-0da9f682fbd4cff40, 00m10s elapsed]
aws_instance.web[0]: Still destroying... [id=i-0da9f682fbd4cff40, 00m20s elapsed]
aws_instance.web[0]: Destruction complete after 30s

Destroy complete! Resources: 1 destroyed.
```

## 5.4 AWS EC2 기반 3계층(Web-WAS-DB) 구성

### 5.4.1 Architecture 디자인

- AWS 실습 목표 아키텍처

![](images/ch05/image3.png)

```
# 요청 흐름은 다음과 같다.
사용자 ─ http://<web-lb DNS>
   │
   ▼
ALB web-lb (인터넷 경계, public-subnet-a/b) ── web-tg (HTTP:80, /healthz)
   │
   ▼
web1 10.0.10.10 / web2 10.0.11.10      NGINX :80 → was.cloud.local:5000
   │
   ▼
NLB was-lb (내부, was-subnet-a/b, TCP:5000) ── was-tg
   │
   ▼
was1 10.0.20.10 / was2 10.0.21.10      Flask :5000
   ├──▶ db.cloud.local     → RDS MySQL :3306 (db-subnet-a 기본 / db-subnet-b 대기)
   └──▶ redis.cloud.local  → ElastiCache Redis OSS :6379 (db-subnet-a, TLS)

관리 접속: 내 PC ─SSH─▶ bastion 10.0.0.10 (public-subnet-a) ─SSH(ProxyJump)─▶ 프라이빗 서버
```

### 5.4.2 Terraform 코드 생성

- 5.4.1 구성도의 모든 리소스(네트워크, 보안 그룹, EC2, 로드 밸런서 2개, RDS, ElastiCache, 내부 DNS)를 테라폼으로 만든다.
- 코드 위치: `ch05/5.4`. 파일은 이 절의 순서(네트워크 → 서버 → RDS → ElastiCache → WAS LB → Web LB)대로 나눴고, 각 파일 주석에 콘솔 설정 항목을 함께 적어 두었다.

#### 1) 파일 구성

```
ch05/5.4
├── versions.tf               # Terraform·AWS 프로바이더 버전, 공통 태그
├── variables.tf              # 입력 변수 (리전, AZ, 키 페어, 관리자 CIDR, DB 암호 등)
├── terraform.tfvars.example  # 변수 값 예시 → terraform.tfvars로 복사해 사용
├── network.tf                # VPC, 서브넷 8개, IGW, NAT GW 2개, 라우팅 테이블
├── security.tf               # 계층별 보안 그룹 7개
├── ec2.tf                    # bastion + web1·web2·was1·was2
├── dns.tf                    # Route 53 프라이빗 호스팅 영역 cloud.local
├── rds.tf                    # RDS MySQL + db.cloud.local
├── elasticache.tf            # ElastiCache Redis OSS + redis.cloud.local
├── was_lb.tf                 # 내부 NLB was-lb + was.cloud.local
├── web_lb.tf                 # 외부 ALB web-lb
└── outputs.tf                # bastion 공인 IP, LB DNS 이름, 엔드포인트 등
```

| 구성도 요소                                        | 테라폼 리소스                                                                          | 파일           | 콘솔 실습 대응 |
| -------------------------------------------------- | -------------------------------------------------------------------------------------- | -------------- | -------------- |
| VPC `mynet`, IGW, 서브넷 8개, NAT GW 2개, 라우팅 | `aws_vpc.mynet`, `aws_subnet.this`, `aws_nat_gateway.nat`, `aws_route_table.*` | network.tf     | -              |
| 계층별 보안 그룹 7개                               | `aws_security_group.*`                                                               | security.tf    | -              |
| bastion, web1·web2, was1·was2 (IP 끝자리 .10)    | `aws_instance.bastion`, `aws_instance.server`                                      | ec2.tf         | -              |
| 내부 DNS `cloud.local`                           | `aws_route53_zone.private`                                                           | dns.tf         | 5.4.5 ~ 5.4.7  |
| RDS (db-a 기본, db-b 대기) + `db.cloud.local`    | `aws_db_instance.mysql`, `aws_route53_record.db`                                   | rds.tf         | 5.4.5 1~2      |
| ElastiCache Redis (db-a) + `redis.cloud.local`   | `aws_elasticache_replication_group.redis`, `aws_route53_record.redis`              | elasticache.tf | 5.4.6          |
| 내부 NLB (TCP:5000) + `was.cloud.local`          | `aws_lb.was`, `aws_lb_target_group.was`, `aws_route53_record.was`                | was_lb.tf      | 5.4.7 6~7      |
| 외부 ALB (HTTP:80, `/healthz`)                   | `aws_lb.web`, `aws_lb_target_group.web`                                            | web_lb.tf      | 5.4.8 3        |

- 테라폼은 **인프라(빈 OS 서버까지)** 만 만든다. 서버 안의 애플리케이션(DB·사용자 생성, Flask, NGINX)은 5.4.5 3, 5.4.7 1~5, 5.4.8 1~2를 따라 직접 구성한다.
- 위 표의 "콘솔 실습 대응" 단계는 테라폼이 이미 만들었으므로, 테라폼으로 실습할 때는 건너뛴다.

#### 2) versions.tf — 프로바이더 설정

```hcl
terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"   # 6.0 이상 7.0 미만
    }
  }
}

provider "aws" {
  region = var.region

  # 태그를 지원하는 모든 리소스에 자동으로 붙는 공통 태그
  default_tags {
    tags = {
      Project   = "ch05-3tier"
      ManagedBy = "terraform"
    }
  }
}
```

- `backend` 블록이 없으므로 State는 이 폴더의 `terraform.tfstate`(로컬 파일)에 저장된다.
- 자격 증명은 코드에 넣지 않는다. `aws configure`로 설정한 프로파일(5.4.3)을 프로바이더가 자동으로 사용한다.

#### 3) variables.tf / terraform.tfvars — 입력 변수

| 변수                  | 기본값                 | 설명                                                            |
| --------------------- | ---------------------- | --------------------------------------------------------------- |
| `region`            | `ap-northeast-2`     | 리전 (서울)                                                     |
| `azs`               | `{ a = 2a, b = 2c }` | 서브넷 접미사 a·b와 가용 영역 매핑 (b는 **2c**)          |
| `vpc_cidr`          | `10.0.0.0/16`        | VPC 주소 범위                                                   |
| `key_name`          | `mykey`              | EC2 키 페어 이름. 테라폼이 만들지 않으므로 미리 생성(5.4.3 4)   |
| `admin_cidr`        | `0.0.0.0/0`          | bastion SSH 허용 범위. **내 공인 IP/32** 로 좁히기를 권장 |
| `instance_type`     | `t3.micro`           | bastion·web·was 공통                                          |
| `db_instance_class` | `db.t3.micro`        | RDS 인스턴스 클래스                                             |
| `db_username`       | `root`               | RDS 마스터 사용자                                               |
| `db_password`       | (없음, `sensitive`)  | RDS 마스터 암호. 반드시 tfvars 등으로 지정                      |
| `db_multi_az`       | `true`               | db-subnet-b에 대기 인스턴스. 비용을 줄이려면 `false`          |
| `redis_node_type`   | `cache.t3.micro`     | ElastiCache 노드 유형                                           |

```hcl
# terraform.tfvars.example → cp terraform.tfvars.example terraform.tfvars
key_name    = "mykey"
admin_cidr  = "203.0.113.10/32" # curl -s https://checkip.amazonaws.com 결과/32
db_password = "rootroot"        # 실습용 RDS 마스터 암호 (8자 이상)

# 비용을 줄이려면
# db_multi_az = false
```

- `sensitive = true`는 plan/apply 출력에서 값을 가릴 뿐, **State 파일에는 평문으로 저장된다.** State 파일을 Git에 올리거나 공유하지 않도록 주의한다.

#### 4) network.tf — VPC, 서브넷, 게이트웨이, 라우팅

```
                AZ a (ap-northeast-2a)         AZ b (ap-northeast-2c)
  public  :  public-subnet-a 10.0.0.0/24    public-subnet-b 10.0.1.0/24    ← ALB, NAT GW, bastion
  web     :  web-subnet-a    10.0.10.0/24   web-subnet-b    10.0.11.0/24   ← web1, web2
  was     :  was-subnet-a    10.0.20.0/24   was-subnet-b    10.0.21.0/24   ← was1, was2, 내부 NLB
  db      :  db-subnet-a     10.0.30.0/24   db-subnet-b     10.0.31.0/24   ← RDS, ElastiCache
```

서브넷 8개를 리소스 블록 8개로 쓰지 않고, `locals`의 맵 하나와 `for_each`로 만든다.

```hcl
locals {
  subnets = {
    "public-subnet-a" = { cidr = "10.0.0.0/24",  az = "a", tier = "public" }
    "public-subnet-b" = { cidr = "10.0.1.0/24",  az = "b", tier = "public" }
    "web-subnet-a"    = { cidr = "10.0.10.0/24", az = "a", tier = "private" }
    ...
    "db-subnet-b"     = { cidr = "10.0.31.0/24", az = "b", tier = "private" }
  }
  # for 표현식으로 계층별 부분 맵 생성
  public_subnets  = { for k, v in local.subnets : k => v if v.tier == "public" }
  private_subnets = { for k, v in local.subnets : k => v if v.tier == "private" }
}

resource "aws_vpc" "mynet" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true # Route 53 프라이빗 호스팅 영역 사용에 필요
  enable_dns_hostnames = true
  tags                 = { Name = "mynet" }
}

resource "aws_subnet" "this" {
  for_each = local.subnets   # each.key = 서브넷 이름, each.value = { cidr, az, tier }

  vpc_id                  = aws_vpc.mynet.id
  cidr_block              = each.value.cidr
  availability_zone       = var.azs[each.value.az]
  map_public_ip_on_launch = each.value.tier == "public"   # 퍼블릭 서브넷만 공인 IP 자동 할당
  tags                    = { Name = each.key, Tier = each.value.tier }
}
```

- 다른 파일에서는 `aws_subnet.this["web-subnet-a"].id`처럼 **서브넷 이름(맵의 키)** 으로 참조한다. State에도 `aws_subnet.this["web-subnet-a"]` 주소로 기록된다.
- NAT 게이트웨이와 프라이빗 라우팅 테이블은 `for_each = var.azs`로 **AZ마다 1개씩** 만든다. 한 AZ 장애가 다른 AZ의 아웃바운드에 영향을 주지 않게 하기 위해서다.

```hcl
resource "aws_nat_gateway" "nat" {
  for_each      = var.azs                                        # a, b
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.this["public-subnet-${each.key}"].id  # NAT는 퍼블릭 서브넷에
  depends_on    = [aws_internet_gateway.igw]
}

resource "aws_route_table" "private" {
  for_each = var.azs
  vpc_id   = aws_vpc.mynet.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat[each.key].id   # 같은 AZ의 NAT로
  }
  tags = { Name = "private-rt-${each.key}" }
}

# 프라이빗 서브넷 6개 → 자기 AZ의 private-rt (예: web-subnet-a → private-rt-a → nat-a)
resource "aws_route_table_association" "private" {
  for_each       = local.private_subnets
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.private[each.value.az].id
}
```

- 퍼블릭 서브넷 2개는 `public-rt`(0.0.0.0/0 → IGW)에 연결된다.

#### 5) security.tf — 보안 그룹 7개

소스를 CIDR 대신 **보안 그룹**으로 지정해 계층 간 흐름만 허용한다. 서버 IP가 바뀌거나 서버가 늘어도 규칙을 고칠 필요가 없다.

```
인터넷 ──80──▶ web-lb-sg(ALB) ──80──▶ web-sg(web1, web2)
web-sg ──5000──▶ was-lb-sg(NLB) ──5000──▶ was-sg(was1, was2)
was-sg ──3306──▶ mysql-sg(RDS)
was-sg ──6379──▶ redis-sg(ElastiCache)
관리자(admin_cidr) ──22──▶ bastion-sg ──22/3306/6379──▶ 각 계층
```

| 보안 그룹      | 인바운드                                                | 붙는 곳     |
| -------------- | ------------------------------------------------------- | ----------- |
| `bastion-sg` | TCP 22 ← `admin_cidr`                                | bastion     |
| `web-lb-sg`  | TCP 80 ← 0.0.0.0/0                                     | ALB web-lb  |
| `web-sg`     | TCP 80 ← web-lb-sg, TCP 22 ← bastion-sg               | web1, web2  |
| `was-lb-sg`  | TCP 5000 ← web-sg                                      | NLB was-lb  |
| `was-sg`     | TCP 5000 ← VPC CIDR(10.0.0.0/16), TCP 22 ← bastion-sg | was1, was2  |
| `mysql-sg`   | TCP 3306 ← was-sg, bastion-sg                          | RDS         |
| `redis-sg`   | TCP 6379 ← was-sg, bastion-sg                          | ElastiCache |

```hcl
resource "aws_security_group" "mysql" {
  name   = "mysql-sg"
  vpc_id = aws_vpc.mynet.id

  ingress {
    description     = "MySQL"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.was.id, aws_security_group.bastion.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "mysql-sg" }
}
```

- **was-sg만 VPC CIDR로 연다.** 인스턴스 대상 NLB는 클라이언트 IP를 보존하므로 was 서버에 도착하는 패킷의 출발지가 NLB가 아니라 web 서버 IP이고, NLB 상태 검사는 NLB 노드의 사설 IP에서 오기 때문이다.
- 테라폼은 AWS가 기본으로 만드는 "전체 허용 egress" 규칙을 지우므로, 모든 그룹에 egress를 명시했다.

#### 6) ec2.tf — bastion과 서버 4대

```hcl
# 최신 Amazon Linux 2023 AMI(x86_64)
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

locals {
  servers = {
    web1 = { subnet = "web-subnet-a", ip = "10.0.10.10", sg = aws_security_group.web.id }
    web2 = { subnet = "web-subnet-b", ip = "10.0.11.10", sg = aws_security_group.web.id }
    was1 = { subnet = "was-subnet-a", ip = "10.0.20.10", sg = aws_security_group.was.id }
    was2 = { subnet = "was-subnet-b", ip = "10.0.21.10", sg = aws_security_group.was.id }
  }
}

resource "aws_instance" "bastion" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = aws_subnet.this["public-subnet-a"].id
  private_ip             = "10.0.0.10"
  vpc_security_group_ids = [aws_security_group.bastion.id]

  # 최초 부팅 시 mysql(mariadb105)·redis-cli(redis6) 클라이언트 설치
  user_data = <<-EOT
    #!/bin/bash
    dnf install -y mariadb105 redis6
  EOT

  tags = { Name = "bastion" }
}

resource "aws_instance" "server" {
  for_each = local.servers

  ami                    = data.aws_ami.al2023.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  subnet_id              = aws_subnet.this[each.value.subnet].id   # 프라이빗 → 공인 IP 없음
  private_ip             = each.value.ip                           # 구성도의 ".10"
  vpc_security_group_ids = [each.value.sg]
  tags                   = { Name = each.key }

  # NAT 경로가 생긴 뒤 만들어야 부팅 시 패키지 저장소에 접근할 수 있다
  depends_on = [aws_route_table_association.private]
}
```

- 사설 IP를 각 서브넷의 `.10`으로 고정해 구성도와 맞췄다. 접속은 `내 PC → bastion(공인 IP) → 10.0.x.10` 순서로 한다(5.4.4 3, 5.4.7 1).
- `most_recent = true`이므로 새 AMI가 나온 뒤 다시 apply하면 인스턴스 **교체**가 계획될 수 있다. plan 결과에서 `must be replaced`를 꼭 확인한다.

#### 7) dns.tf — 내부 DNS `cloud.local`

```hcl
resource "aws_route53_zone" "private" {
  name = "cloud.local"
  vpc {                       # vpc 블록이 있으면 프라이빗 호스팅 영역
    vpc_id = aws_vpc.mynet.id
  }
}
```

- RDS·ElastiCache·NLB 엔드포인트는 다시 만들 때마다 바뀌는 긴 AWS 주소다. 애플리케이션(app.py, NGINX 설정)은 고정 이름(`db`/`redis`/`was.cloud.local`)만 알고, 실제 주소는 CNAME 레코드가 가리키게 한다.
- 레코드는 각 리소스 파일(rds.tf, elasticache.tf, was_lb.tf)에서 등록한다.

#### 8) rds.tf — RDS MySQL (5.4.5 1~2)

```hcl
resource "aws_db_subnet_group" "mysql" {
  name       = "mysql"
  subnet_ids = [aws_subnet.this["db-subnet-a"].id, aws_subnet.this["db-subnet-b"].id]
}

resource "aws_db_instance" "mysql" {
  identifier        = "mysql"
  engine            = "mysql"
  engine_version    = "8.4"
  instance_class    = var.db_instance_class
  allocated_storage = 20
  storage_type      = "gp3"
  username          = var.db_username      # root
  password          = var.db_password

  db_subnet_group_name   = aws_db_subnet_group.mysql.name
  vpc_security_group_ids = [aws_vpc.mynet.default_security_group_id, aws_security_group.mysql.id]
  publicly_accessible    = false
  multi_az               = var.db_multi_az
  availability_zone      = var.db_multi_az ? null : var.azs["a"]   # 단일 AZ면 2a 고정

  backup_retention_period = 1
  skip_final_snapshot     = true    # 실습용: destroy 시 최종 스냅샷 생략
  deletion_protection     = false
  apply_immediately       = true
}

resource "aws_route53_record" "db" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "db.cloud.local"
  type    = "CNAME"
  ttl     = 60
  records = [aws_db_instance.mysql.address]   # address = 포트 없는 호스트 이름
}
```

- 콘솔 실습(5.4.5 1)과 같이 식별자 `mysql`, 마스터 사용자 `root`, 보안 그룹 `default`·`mysql-sg`로 만든다.
- 다중 AZ 장애 조치 시 엔드포인트가 가리키는 IP가 바뀌므로 A 레코드가 아니라 **CNAME**으로 엔드포인트 이름을 가리킨다.
- 애플리케이션용 DB와 사용자(frodo)는 만들지 않는다. 5.4.5 3을 따라 bastion에서 SQL로 만든다.

#### 9) elasticache.tf — ElastiCache Redis OSS (5.4.6)

```hcl
resource "aws_elasticache_subnet_group" "redis" {
  name       = "redis"
  subnet_ids = [aws_subnet.this["db-subnet-a"].id, aws_subnet.this["db-subnet-b"].id]
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id = "redis"
  description          = "session store"
  engine               = "redis"
  engine_version       = "7.1"
  parameter_group_name = "default.redis7"   # 클러스터 모드 비활성화
  node_type            = var.redis_node_type
  port                 = 6379

  num_cache_clusters          = 1               # 기본 1 + 복제본 0
  preferred_cache_cluster_azs = [var.azs["a"]]  # db-subnet-a
  multi_az_enabled            = false
  automatic_failover_enabled  = false

  subnet_group_name  = aws_elasticache_subnet_group.redis.name
  security_group_ids = [aws_vpc.mynet.default_security_group_id, aws_security_group.redis.id]

  snapshot_retention_limit   = 0      # 자동 백업 해제
  transit_encryption_enabled = true   # TLS → redis-cli --tls 로 접속
  at_rest_encryption_enabled = true
  apply_immediately          = true
}

resource "aws_route53_record" "redis" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "redis.cloud.local"
  type    = "CNAME"
  ttl     = 60
  records = [aws_elasticache_replication_group.redis.primary_endpoint_address]
}
```

- `aws_elasticache_cluster`가 아니라 **복제 그룹** 리소스를 쓴다. 전송 중 암호화(TLS) 같은 옵션은 복제 그룹에서만 지원되고, 콘솔에서 만드는 Redis OSS 캐시도 내부적으로 복제 그룹이다.
- 용도는 Flask의 세션 저장소다. 세션을 Redis에 두므로 NLB가 요청을 was1·was2 어느 쪽으로 보내도 로그인이 유지된다(5.4.11에서 확인).

#### 10) was_lb.tf — 내부 NLB (5.4.7 6~7)

```hcl
resource "aws_lb_target_group" "was" {
  name        = "was-tg"
  target_type = "instance"
  protocol    = "TCP"
  port        = 5000
  vpc_id      = aws_vpc.mynet.id
  health_check {
    protocol            = "TCP"            # 5000 포트로 TCP 연결이 되면 정상
    port                = "traffic-port"
    healthy_threshold   = 5
    unhealthy_threshold = 2
    timeout             = 10
    interval            = 30
  }
}

resource "aws_lb_target_group_attachment" "was" {
  for_each         = toset(["was1", "was2"])
  target_group_arn = aws_lb_target_group.was.arn
  target_id        = aws_instance.server[each.key].id
  port             = 5000
}

resource "aws_lb" "was" {
  name               = "was-lb"
  load_balancer_type = "network"
  internal           = true
  subnets            = [aws_subnet.this["was-subnet-a"].id, aws_subnet.this["was-subnet-b"].id]
  security_groups    = [aws_security_group.was_lb.id]   # NLB 보안 그룹은 생성 시에만 지정 가능
}

resource "aws_lb_listener" "was" {
  load_balancer_arn = aws_lb.was.arn
  protocol          = "TCP"
  port              = 5000
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.was.arn
  }
}

resource "aws_route53_record" "was" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "was.cloud.local"
  type    = "CNAME"
  ttl     = 60
  records = [aws_lb.was.dns_name]
}
```

- web 계층의 NGINX는 `was.cloud.local:5000` 하나만 바라보고(5.4.8 2-2), NLB가 was1·was2로 분산한다.

#### 11) web_lb.tf — 외부 ALB (5.4.8 3)

```hcl
resource "aws_lb_target_group" "web" {
  name        = "web-tg"
  target_type = "instance"
  protocol    = "HTTP"
  port        = 80
  vpc_id      = aws_vpc.mynet.id
  health_check {
    protocol            = "HTTP"
    path                = "/healthz"
    port                = "traffic-port"
    matcher             = "200"
    healthy_threshold   = 5
    unhealthy_threshold = 2
    timeout             = 5
    interval            = 30
  }
}

resource "aws_lb_target_group_attachment" "web" {
  for_each         = toset(["web1", "web2"])
  target_group_arn = aws_lb_target_group.web.arn
  target_id        = aws_instance.server[each.key].id
  port             = 80
}

resource "aws_lb" "web" {
  name               = "web-lb"
  load_balancer_type = "application"
  internal           = false
  subnets            = [aws_subnet.this["public-subnet-a"].id, aws_subnet.this["public-subnet-b"].id]
  security_groups    = [aws_vpc.mynet.default_security_group_id, aws_security_group.web_lb.id]
}

resource "aws_lb_listener" "web" {
  load_balancer_arn = aws_lb.web.arn
  protocol          = "HTTP"
  port              = 80
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}
```

- 상태 검사 경로 `/healthz`는 NGINX가 WAS로 프록시해 Flask가 응답한다. 즉 **web·was 두 계층이 모두 동작해야** healthy가 된다.
- 대상 그룹의 상태 검사 임계값(정상 5회, 비정상 2회, 간격 30초)은 콘솔 기본값과 같게 명시했다.
- 애플리케이션을 설치하기 전에는 두 대상 그룹 모두 `unhealthy`로 보이는 것이 정상이다. was-tg는 Flask가 5000번 포트로 뜨면, web-tg는 NGINX가 `/healthz`를 WAS로 프록시해 200을 받으면 `healthy`로 바뀐다.

#### 12) outputs.tf — 출력 값

| 출력                                                                              | 내용                                                  | 사용처                                    |
| --------------------------------------------------------------------------------- | ----------------------------------------------------- | ----------------------------------------- |
| `bastion_public_ip`                                                             | bastion 공인 IP                                       | `ssh -i ~/keys/mykey.pem ec2-user@<IP>` |
| `server_private_ips`                                                            | `{ web1 = "10.0.10.10", ..., was2 = "10.0.21.10" }` | bastion에서 각 서버 접속                  |
| `web_lb_dns_name`                                                               | 외부 ALB 주소                                         | 브라우저 접속, 외부 DNS `www` CNAME 값  |
| `was_lb_dns_name`                                                               | 내부 NLB 주소                                         | `was.cloud.local`이 가리키는 값         |
| `rds_endpoint`                                                                  | RDS 엔드포인트                                        | `db.cloud.local`이 가리키는 값          |
| `redis_endpoint`                                                                | Redis 기본 엔드포인트                                 | `redis.cloud.local`이 가리키는 값       |
| `internal_dns`                                                                  | `db`/`redis`/`was.cloud.local`                  | 애플리케이션 설정                         |
| `vpc_id`, `public_subnet_ids`, `private_subnet_ids`, `security_group_ids` | 네트워크·보안 그룹 ID                                | 확인용                                    |

```bash
terraform output                          # 전체
terraform output -raw bastion_public_ip   # 따옴표 없이 값만 (스크립트에서 사용)
```

> **비용 주의**: NAT 게이트웨이 2개, ALB·NLB, RDS Multi-AZ, ElastiCache가 시간당 과금된다. 실습이 끝나면 바로 `terraform destroy`로 삭제한다(5.4.12). 비용을 줄이려면 `terraform.tfvars`에 `db_multi_az = false`를 넣는다.

### 5.4.3 Terraform 환경 설정

```
# 1. Terraform 설치
# 1.1 MacOS 환경
# HashiCorp 공식 저장소 추가
> cd ../5.4
> brew tap hashicorp/tap
> brew install hashicorp/tap/terraform
> terraform version
Terraform v1.17.2
on darwin_arm64
+ provider registry.terraform.io/hashicorp/aws v6.73.0

# 1.2 Ubuntu 환경
> sudo snap install terraform --classic
Download snap "terraform" (833) from channel "stable"                                                                                              -
terraform 1.12.2 from Snapcrafters✪ installed

> terraform -version
> sudo apt update
> sudo apt install -y unzip curl

# curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
> curl "https://awscli.amazonaws.com/awscli-exe-linux-aarch64.zip" -o "awscliv2.zip"
> unzip awscliv2.zip
> sudo ./aws/install
> aws –version
> sudo ./aws/install --update


# 2. AWS CLI 설정하기
# 2.1 User 키 생성
```

![](images/ch05/image4.png)

![](images/ch05/image5.png)

![](images/ch05/image6.png)

![](images/ch05/image7.png)

![](images/ch05/image8.png)

```
# 2.2 CLI credential 설정하기
> aws configure
AWS Access Key ID [****************SXUI]:
```

![](images/ch05/image9.png)

```
# 3. SSH 키 페어 생성하기
# 3.1 AWS 콘솔에서 [EC2 > 네트워크 및 보안 > 키 페어 > 키 페어 생성]를 클릭, 아래와 같이 설정하여 생성한다.
# - 이름: mykey
# - 키 페어 유형: RSA
# - 프라이빗 키 파일 형식: .pem
```

![](images/ch05/image10.png)

```
# 3.2 다운로드 받은 mykey.pem 파일을 ~/keys 디렉토리에 복사한다.
> mkdir -p ~/keys
> ls ~/keys
mykey.pem
```

### 5.4.4 Terraform 실행

```
# 1. 실행
> cd ch05/5.4
> curl -s https://checkip.amazonaws.com
58.235.174.52
> cp terraform.tfvars.example terraform.tfvars
# admin_cidr, db_password 수정
key_name    = "mykey"
admin_cidr  = "58.235.174.52/32"  # curl -s https://checkip.amazonaws.com 결과/32
db_password = "rootroot"         # 실습용 RDS 마스터 암호 (8자 이상)

# 비용을 줄이려면
db_multi_az = false

> terraform init
> terraform plan
> terraform apply -auto-approve
...
Apply complete! Resources: 55 added, 0 changed, 0 destroyed.

Outputs:

bastion_public_ip = "3.38.212.1"
internal_dns = {
  "db" = "db.cloud.local"
  "redis" = "redis.cloud.local"
  "was" = "was.cloud.local"
}
private_subnet_ids = [
  "subnet-0a4357724fe2b5428",
  "subnet-0b64bb895fb3d45d5",
  "subnet-02e9d5c8345f0364e",
  "subnet-0ea08481e71d70a80",
  "subnet-010e3968b6b0f493e",
  "subnet-0fcdd74e15cbaa36a",
]
public_subnet_ids = [
  "subnet-0733bae7c2a874cac",
  "subnet-00af7f0b1d02a3f59",
]
rds_endpoint = "mysql.cj060igks4xp.ap-northeast-2.rds.amazonaws.com"
redis_endpoint = "master.redis.7fv9ao.apn2.cache.amazonaws.com"
security_group_ids = {
  "bastion" = "sg-04f2f646eaee8034a"
  "mysql" = "sg-0cd7f1952fa07aef1"
  "redis" = "sg-01b12f484614d7259"
  "was" = "sg-080415a50e1fcac5e"
  "was_lb" = "sg-04d64ee7fe7edbee6"
  "web" = "sg-0f7c808f4d1e49f99"
  "web_lb" = "sg-0d987363c67e9452c"
}
server_private_ips = {
  "was1" = "10.0.20.10"
  "was2" = "10.0.21.10"
  "web1" = "10.0.10.10"
  "web2" = "10.0.11.10"
}
vpc_id = "vpc-0fce745dbb054774e"
was_lb_dns_name = "was-lb-e439e7baa6b06049.elb.ap-northeast-2.amazonaws.com"
web_lb_dns_name = "web-lb-764780384.ap-northeast-2.elb.amazonaws.com"

> terraform output

# 2. 생성 확인
```

![](images/ch05/image11.png)

```
# 3. bastion ssh 접속 테스트
> ssh -i ~/keys/mykey.pem ec2-user@$(terraform output -raw bastion_public_ip)
The authenticity of host '3.38.212.1 (3.38.212.1)' can't be established.
ED25519 key fingerprint is SHA256:VcWkmoWL3DFUZ/CgyOEy9d+BwTG+4TCria9wkflivGc.
This key is not known by any other names.
Are you sure you want to continue connecting (yes/no/[fingerprint])? yes
Warning: Permanently added '3.38.212.1' (ED25519) to the list of known hosts.
   ,     #_
   ~\_  ####_        Amazon Linux 2023
  ~~  \_#####\
  ~~     \###|
  ~~       \#/ ___   https://aws.amazon.com/linux/amazon-linux-2023
   ~~       V~' '->
    ~~~         /
      ~~._.   _/
         _/ _/
       _/m/'
[ec2-user@ip-10-0-0-10 ~]$
```

### 5.4.5 RDS 구성하기 

#### 1) 수작업으로 생성하기 (생략)

```
#################
# 1. RDS 생성하기
# AWS 콘솔에서 [Aurora and RDS > 데이터베이스 > 데이터베이스 생성]을 클릭하여 아래와 같이 설정한다.
# - 엔진 옵션: MySQL
# - 템플릿: 샌드박스 혹은 프리 티어
```

![](images/ch05/image12.png)

![](images/ch05/image13.png)

![](images/ch05/image14.png)

```
# 자격증명에서 마스터 사용자 이름을 admin에서 root로 변경한다.
# - DB 인스턴스 식별자: mysql
# - 마스터 사용자 이름: root
# - 마스터 암호: rootroot
```

![](images/ch05/image15.png)

```
# - Virtual Privae Cloud(VPC): mynet
```

![](images/ch05/image16.png)

```
# - 기존 VPC 보안 그룹: default, mysql-sg
```

![](images/ch05/image17.png)

```
# 나머지는 기본으로 두고 데이터베이스 생성을 클릭한다.
```

![](images/ch05/image18.png)

```
###########################
# 2. Route 53에 레코드 등록
```

![](images/ch05/image19.png)

![](images/ch05/image20.png)

```
# 레코드 생성
# - 레코드 이름: db
# - 레코드 유형: CNAME
# - 값: mysql.cni408w662wu.ap-northeast-2.rds.amazonaws.com
```

![](images/ch05/image21.png)

![](images/ch05/image22.png)

#### 2) 수작업으로 설정하기

```
######################
# 1. Bastion에 접속하기
> chmod 400 ~/keys/mykey.pem
> ls -al ~/keys
total 8
drwxr-xr-x   3 iwon-yong  staff    96 11 20 14:01 .
drwxr-x---+ 50 iwon-yong  staff  1600 11 21 13:37 ..
-r--------@  1 iwon-yong  staff  1674 11 20 13:59 mykey.pem 

# 방법1
cd ~/dev/workspace/tf/ch05/5.4
> ssh -i ~/keys/mykey.pem ec2-user@$(terraform output -raw bastion_public_ip)

# 방법2
> vi ~/.ssh/config
# terraform 예제 5.4
Host bastion
    HostName 3.36.108.174
    User ec2-user
    IdentityFile ~/keys/mykey.pem
    ForwardAgent yes

Host web-a
    HostName 10.0.10.10
    User ec2-user
    ProxyJump bastion
    ForwardAgent yes

> ssh -i ~/keys/mykey.pem ec2-user@3.36.108.174
> ssh bastion
   ,     #_
   ~\_  ####_        Amazon Linux 2023
  ~~  \_#####\
  ~~     \###|
  ~~       \#/ ___   https://aws.amazon.com/linux/amazon-linux-2023
   ~~       V~' '->
    ~~~         /
      ~~._.   _/
         _/ _/
       _/m/'


# 2. Bastion에서 DB 설정하기
[ec2-user@ip-10-0-0-10 ~]$ mysql -h db.cloud.local -u root -p
Enter password: rootroot
Welcome to the MariaDB monitor.  Commands end with ; or \g.
Your MySQL connection id is 29
Server version: 8.0.43 Source distribution

Copyright (c) 2000, 2018, Oracle, MariaDB Corporation Ab and others.

Type 'help;' or '\h' for help. Type '\c' to clear the current input statement.

MySQL [(none)]> 

# Database 생성
MySQL [(none)]> CREATE DATABASE frodo CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
Query OK, 1 row affected (0.014 sec)

# User 생성 및 권한 부여
MySQL [(none)]> CREATE USER 'frodo'@'%' IDENTIFIED BY 'Frodo5020!!';
Query OK, 0 rows affected (0.012 sec)

MySQL [(none)]> GRANT ALL PRIVILEGES ON frodo.* TO 'frodo'@'%';
Query OK, 0 rows affected (0.006 sec)

MySQL [(none)]> exit
Bye

# 생성한 User로 접속 확인
[ec2-user@ip-10-0-0-10 ~]$ mysql -h db.cloud.local -u frodo -p
Enter password: Frodo5020!!
Welcome to the MariaDB monitor.  Commands end with ; or \g.
Your MySQL connection id is 31
Server version: 8.0.43 Source distribution

Copyright (c) 2000, 2018, Oracle, MariaDB Corporation Ab and others.

Type 'help;' or '\h' for help. Type '\c' to clear the current input statement.

# Table 생성
MySQL [(none)]> show databases;
+--------------------+
| Database           |
+--------------------+
| frodo              |
| information_schema |
| performance_schema |
+--------------------+
3 rows in set (0.008 sec)

MySQL [(none)]> use frodo;
Database changed
MySQL [frodo]>

# table 만들기
MySQL [frodo]> CREATE TABLE users (    id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(50) NOT NULL,
    password VARCHAR(255) NOT NULL
);

Query OK, 0 rows affected (0.041 sec)

MySQL [frodo]> show tables;
+-----------------+
| Tables_in_frodo |
+-----------------+
| users           |
+-----------------+
1 row in set (0.002 sec)

MySQL [frodo]> exit
Bye
```

### 5.4.6 Amazon ElastiCache 설정하기 (생략)

- Amazon ElastiCache는 AWS에서 제공하는 완전 관리형 인메모리 캐시(In-Memory Cache) 서비스이다. 애플리케이션에서 자주 사용하는 데이터를 메모리(RAM)에 저장하여 데이터베이스 접근 횟수를 줄이고, 서비스의 응답 속도와 처리 성능을 향상시키는 역할을 한다. 쉽게 말하면, 데이터베이스에 매번 접근하지 않고 자주 사용하는 데이터를 빠른 메모리에 임시 저장해 두는 서비스이다.

![](images/ch05/image23.jpeg)

```
# 1. ElastiCache 생성
# AWS 콘솔에서 ElastiCache로 이동하고 [지금 시작]을 클릭한다.
```

![](images/ch05/image24.png)

```
# 아래와 같이 구성 정보를 선택한다.
# - 엔진: Redis OSS 혹은 Valkey
# - 배포 옵션: 노드 기반 캐시
# - 생성 방법: 클러스터 캐시
# - 클러스터 모드: 비활성화됨
```

![](images/ch05/image25.png)

```
# 클러스터 이름을 입력한다.
# - 이름: redis
```

![](images/ch05/image26.png)

```
# - 위치: AWS 클라우드
# - 다중 AZ: 사용 안함
# - 자동 장애 조치: 사용 안함
```

![](images/ch05/image27.png)

```
# 캐시 설정
# - 복제본 개수: 0
```

![](images/ch05/image28.png)

```
# 연결
# - 서브넷 그룹: 새 서브넷 그룹 생성
# - 이름: redis
# - VPC ID: mynet
```

![](images/ch05/image29.png)

```
# 보안 설정에서 나머지는 기본으로 두고 보안 그룹에서 [관리]를 클릭한다.
```

![](images/ch05/image30.png)

```
# 아래와 같이 default와 redis-sg를 선택한다.
```

![](images/ch05/image31.png)

![](images/ch05/image32.png)

```
# 자동 백업을 해제한다.
```

![](images/ch05/image33.png)

```
# 유지 관리와 로그 설정을 아래와 같이 진행하고 [다음]을 클릭한다.
```

![](images/ch05/image34.png)

```
# 검토 단계에서 확인 후 생성 버튼을 클릭한다.

# 2. Route 53에 레코드 등록
```

![](images/ch05/image19.png)

```
# 아래 등록 화면에서 레코드 이름을 redis라고 입력하고 값에 ElastiCache 생성 시 등록되는 기본 엔드포인트 주소를
# 등록한다. 등록시 포트 번호는 제외한다.
# - 레코드 이름: redis, 레코드 유형: CNAME
# - 값: master.redis.kjzzeu.apn2.cache.amazonaws.com
```

![](images/ch05/image35.png)

![](images/ch05/image36.png)

### 5.4.7 WAS 구성하기

```
# 1. was1(10.0.20.10) 서버 접속하기
# 오랜된 키를 지우고 접속한다. (terraform으로 다시 설치한 경우)
> ssh-keygen -f ~/.ssh/known_hosts -R 10.0.20.10

# 방법1: 내 PC에서 ProxyJump로 한 번에 접속
> eval $(ssh-agent)
> ssh-add ~/keys/mykey.pem
> ssh -J ec2-user@$(terraform output -raw bastion_public_ip) ec2-user@10.0.20.10

# 방법2: ~/.ssh/config 등록 (반복 접속에 권장)
Host bastion
    HostName 15.165.235.30  # bastion ip로 변경
    User ec2-user
    IdentityFile ~/keys/mykey.pem

Host was1
    HostName 10.0.20.10
    User ec2-user
    IdentityFile ~/keys/mykey.pem
    ProxyJump bastion

# 2. 필요 항목 설치
# pip 설치
> sudo dnf install -y python3-pip

# 시스템 패키지 설치 (mysqlclient 빌드 필수)
# 아래와 같이 MariaDB 공식 저장소를 등록한다.
> sudo tee /etc/yum.repos.d/MariaDB.repo > /dev/null << 'EOF'
[mariadb]
name=MariaDB
baseurl=https://rpm.mariadb.org/10.11/rhel/9/x86_64
gpgkey=https://rpm.mariadb.org/RPM-GPG-KEY-MariaDB
gpgcheck=1
enabled=1
EOF

# 저장소 캐시 초기화 및 업데이트
> sudo dnf clean all
sudo dnf makecache

# MariaDB 개발 패키지 설치
> sudo dnf install MariaDB-devel -y

# 기타 개발 도구 설치
> sudo dnf groupinstall "Development Tools" -y
sudo dnf install gcc python3-devel -y
sudo dnf install openssl-devel -y
sudo dnf install -y mariadb-connector-c-devel pkgconf-pkg-config
sudo dnf install -y gcc python3-devel openssl-devel zlib zlib-devel 
sudo dnf install -y mariadb-connector-c

# Python 패키지 설치
> pip install Flask Flask-WTF Flask-Login Flask-MySQLdb mysqlclient Flask-Session Werkzeug redis

# 3. 코드 구성
# git 설치
> sudo dnf install git -y

# 코드 clone
> mkdir -p ~/app/ && cd $_
git clone https://github.com/frodo5020/mywas2.git
cd mywas2

# 코드 실행
> python3 app.py
Press CTRL+C to quit

# 테스트
# bastion에서 접속해 본다.
> ssh -i ~/keys/mykey.pem ec2-user@$(terraform output -raw bastion_public_ip)

[ec2-user@ip-10-0-0-10 ~]$ curl http://10.0.20.10:5000
<!doctype html>
<html lang=en>
<title>Redirecting...</title>
<h1>Redirecting...</h1>
<p>You should be redirected automatically to the target URL: <a href="/login">/login</a>. If not, click the link.

# 4. Application Systemd에 등록하기
# systemd 서비스 파일 생성
> sudo tee /etc/systemd/system/mywas.service > /dev/null <<EOF
[Unit]
Description=Flask Web App
After=network.target

[Service]
User=ec2-user
WorkingDirectory=/home/ec2-user
ExecStart=/usr/bin/python3 /home/ec2-user/app/mywas2/app.py
Restart=always

[Install]
WantedBy=multi-user.target
EOF

# 서비스 등록 및 실행
> sudo systemctl daemon-reload
sudo systemctl enable mywas
sudo systemctl start mywas

# 5. was2 구성하기
# was2(10.0.21.10)에 접속해서 같은 방법으로 설정한다.

# 6. LoadBalancer 구성하기
# 대상 그룹 생성하기
# AWS 콘솔에서 [EC2 > 로드밸런싱 > 대상 그룹 > 대상 그룹 생성]을 클릭한다.
# - 대상 유형: 인스턴스
# - 대상 그룹 이름: was-tg
# - 포로토콜: TCP, 포트: 5000
# - VPC: 10.0.0.0/16
```

![](images/ch05/image37.png)

```
# 상태 검사를 TCP로 변경한다. 나머지는 Default로 두고 [다음]을 클릭한다.
```

![](images/ch05/image38.png)

```
# 대상 드록 페이지가 나오면 사용 가능한 인스턴스 중에서 was-a와 was-b를 선택한 후 [아래에 보류 중인 것으로 포함]을 클릭한다.
```

![](images/ch05/image39.png)

```
# 대상이 포함되면 [다음]을 클릭한다.
```

![](images/ch05/image40.png)

![](images/ch05/image41.png)

```
# 6-2. 로드 밸런서 생성하기
# AWS 콘솔에서 [EC2 > 로드 밸런싱 > 로드 밸런서 > 로드 밸런서 생성]을 클릭한다.
# Network Load Balancer에서 생성를 클릭한다.
```

![](images/ch05/image42.png)

```
# 기본 구성
# - 로드 밸랜서 이름: was-lb
# - 체계: 내부
```

![](images/ch05/image43.png)

```
# 네트워크 매핑
# - VPC: 10.0.0.0/16
# - 가용 영역 및 서브넷: 아래와 같이 was 서브넷을 각각 선택
```

![](images/ch05/image44.png)

```
# 보안 그룹
# 아래와 같이 보안 그룹을 선택한다.
```

![](images/ch05/image45.png)

```
# 리스너 및 라우팅
# - 프로토콜: TCP, 포트: 5000, 기본 작업: was-tg
# 나머지는 기본으로 두고 [생성] 버튼을 클릭한다.
```

![](images/ch05/image46.png)

```
# 7. Route 53에 레코드 등록
```

![](images/ch05/image19.png)

```
# 아래 등록 화면에서 레코드 이름을 was라고 입력하고 값에는 앞에서 생성한 로드밸런서의 DNS이름을 입력한다.
# 그리고 레코드 생성을 클릭한다.
```

![](images/ch05/image47.png)

### 5.4.8 Web VM 구성하기

```
# 1. web에 접속하기
# web1 ec2(10.0.10.10), web2 ec2(10.0.11.10)으로 접속한다. 그리고 아래 작업은 두 서버에서 모두 진행한다.
> ssh -J ec2-user@$(terraform output -raw bastion_public_ip) ec2-user@10.0.10.10

# 2. NGINX 구성하기
# NGINX 설치
> sudo dnf install -y nginx
sudo systemctl enable nginx --now

# NGINX 설정 파일 구성하기
> sudo tee /etc/nginx/conf.d/lb.conf > /dev/null <<EOF
upstream backend_servers {
    server was.cloud.local:5000;
}

server {
    listen 80;

    location / {
        proxy_pass http://backend_servers;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
}
EOF

# NGINX 재 시작
> sudo systemctl restart nginx

# SELinux 보안 정책 수정
> sudo setenforce 0 
sudo sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config

# 3. 로드 밸런서 구성하기
# 3.1 대상 그룹 생성하기
# AWS 콘솔에서 [EC2 > 로드 밸런싱 > 대상 그룹 > 대상 그룹 생성]을 클릭한다.
# - 대상 유형: 인스턴스
# - 대상 그룹 이름: web-tg
# - 프로토콜: HTTP, 포트: 80
# - VPC: mynet
```

![](images/ch05/image48.png)

```
# 상태 검사에서 상태 검사 경로를 /healthz로 지정하고 [다음] 버튼을 클릭한다.
```

![](images/ch05/image49.png)

```
# 대상 등록 페이지가 나오면 web1과 web2를 선택해서 [아래에 보류 중인 것으로 포함]을 클릭한다.
```

![](images/ch05/image50.png)

```
# 대상 보기가 아래와 같이 나오면 [다음]을 클릭한다.
```

![](images/ch05/image51.png)

```
# [대상 그룹 생성]을 클릭한다.
```

![](images/ch05/image52.png)

```
# 3-2. 로드 밸런서 생성하기
# AWS 콘솔에서 [EC2 > 로드 밸런싱 > 로드 밸런서 > 로드 밸런서 생성]을 클릭한다.
# Application Load Balancer의 [생성]을 클릭한다.
```

![](images/ch05/image53.png)

![](images/ch05/image54.png)

```
# 네트워크 매핑
# 아래와 같이 VPC를 선택하고 서브넷은 각각 public-subnet-a와 public-subnet-b를 선택한다.
```

![](images/ch05/image55.png)

```
# 보안 그룹
# 아래와 같이 보안 그룹은 default와 web-lg-sg를 선택한다.
```

![](images/ch05/image56.png)

```
# 리스너 및 라우팅
# 앞에서 만든 대상 그룹을 선택한다. 나머지는 기본으로 두고 [생성] 버튼을 클릭한다.
```

![](images/ch05/image57.png)

```
# 4. 접속 테스트
# 로드 밸런서가 정상적으로 생성되면, 아래와 같이 DNS 이름이 나온다. 해당 주소로 외부에서 접속이 가능하다.
```

![](images/ch05/image58.png)

[http://web-lb-764780384.ap-northeast-2.elb.amazonaws.com](http://web-lb-764780384.ap-northeast-2.elb.amazonaws.com/login) (o)

https://web-lb-764780384.ap-northeast-2.elb.amazonaws.com (x)

![](images/ch05/image59.png)

### 5.4.9 Data Migration

```
# 1. 기존 데이터 백업 받기
# 1-1. DB 서버에 접속하기

# 1-2. 데이터 백업 받기
mysqldump -u frodo -p --no-tablespaces frodo > frodo_backup.sql

# 1-3. 백업 파일 다운로드 받기
scp vagrant@192.168.56.100:/home/vagrant/frodo_backup.sql .

# 2. Import 하기
# 2-1. DB Import 하기
scp vagrant@192.168.56.100:/home/vagrant/frodo_backup.sql .

# 2-2. 백업 상태 확인하기
mysql -h db.cloud.local -u frodo -p
use frodo
select * from users;

# 3. 접속 테스트
# 로드 밸런서의 DNS 이름을 확인한 후 접속한다.
```

![](images/ch05/image58.png)

```
# 아래와 같이 Login 화면이 나오면 생성했던 계정 중 하나로 접속 테스트를 한다.
```

![](images/ch05/image60.png)

```
# Login이 정상적으로 되면 Migration은 성공한 것이다.
```

![](images/ch05/image61.png)

### 5.4.10 외부 DNS 등록하기

```
# 1. 도메인 가입하기
https://내도메인.한국/
```

![](images/ch05/image62.png)

```
# 2. DNS 레코드 추가하기
```

![](images/ch05/image63.png)

```
# 3. 접속 테스트
# http://www.[등록한 도메인]
```

![](images/ch05/image64.png)

### 5.4.11 Redis session 확인하기

```
# 1. redis CLI 설치
# 아래 작업은 Bastion 호스트에서 진행한다.
sudo yum install -y gcc jemalloc-devel make

# Redis 소스 다운로드
curl -O http://download.redis.io/releases/redis-7.2.4.tar.gz
tar xzf redis-7.2.4.tar.gz
cd redis-7.2.4

# 컴파일
sudo dnf install -y openssl-devel
make BUILD_TLS=yes

# redis-cli만 복사해서 사용 가능
sudo cp src/redis-cli /usr/local/bin/

# 2. redis 접속하기
# 접속
redis-cli -h redis.cloud.local -p 6379 --tls

# 세션 키 찾기
SCAN 0 MATCH session:*
```

### 5.4.12 삭제

#### 1) Terraform으로 삭제

```Shell
> cd ch05/5.4
> terraform destroy -auto-approve
```

#### 2) 수작업으로 삭제 (생략)

```
# 1. 로드 밸런서 삭제

# 2. Redis OSS 캐시 삭제
# [Amazon ElastiCache > 리소스 > Redis OSS 캐시] 삭제
```

![](images/ch05/image65.png)

```
# 3. RDS 삭제
```

![](images/ch05/image66.png)

![](images/ch05/image67.png)

```
# 4. [Route 53 > 호스팅 영역 > cloud.local] 선택하여 아래와 같이 해당 레코드를 삭제한다.
```

![](images/ch05/image68.png)

```
# 5. terraform destroy
ubuntu@k8s-worker3:~/dev/workspace/cloud/tf/ch05/5.4$ terraform destroy
...(생략)...
Destroy complete! Resources: 55 destroyed. 

# 6. 키 페어 삭제
```

![](images/ch05/image69.png)

### 5.4.13 비용 정산

- 과금 정보 및 비용 관리(Billing and Cost Management) > 청구서 > 서비스별 요금

![](images/ch05/image70.png)

![](images/ch05/image71.png)

## 5.5 GCP GKE 기반의 실무 실습

### 5.5.1 terraform 코드 작성

- main.tf

| [ch05/5.5/main.tf]                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1  2  3  4  5  6  7  8  9  10  11  12  13  14  15  16  17  18  19  20  21  22  23  24  25  26  27  28  29  30  31  32  33  34  35  36  37  38  39  40  41  42  43  44  45  46  47  48  49  50  51  52  53  54  55  56  57  58  59  60  61  62  63  64  65  66  67  68  69  70  71  72  73  74  75  76  77  78  79  80  81  82  83  84  85  86  87  88  89  90  91  92  93  94  95  96  97  98  99  100  101  102  103  104  105  106  107  108  109  110  111  112  113  114  115  116  117  118  119  120  121  122  123  124  125  126  127  128  129  130  131  132  133  134  135  136  137  138  139  140  141  142  143  144  145  146  147  148  149  150  151  152 | terraform {  required_version = ">= 1.3.0"  required_providers {  google = {  source  = "hashicorp/google"  version = "~> 4.0"  }  }  }  provider "google" {  project = var.project  region  = var.region  # zone는 node pool에서 사용할 수 있으므로 variables로 전달  }  # 필요한 Google API 활성화 (선택적 — 활성화 되어 있지 않으면 필요)  resource "google_project_service" "enable_services" {  for_each = toset([  "container.googleapis.com",  "compute.googleapis.com",  "iam.googleapis.com",  "servicenetworking.googleapis.com",  "cloudresourcemanager.googleapis.com",  "monitoring.googleapis.com",  "logging.googleapis.com",  ])  service            = each.key  disable_on_destroy = false  project            = var.project  }  # VPC (기본적으로 자동으로 생성된 네트워크를 쓸 수도 있지만 예시로 별도 VPC 생성)  resource "google_compute_network" "vpc" {  name                    = "${var.cluster_name}-vpc" <br> auto_create_subnetworks = false <br> project                 = var.project <br> } <br> resource "google_compute_subnetwork" "subnet" { <br> name          = "${var.cluster_name}-subnet"  ip_cidr_range = var.subnet_cidr  region        = var.region  network       = google_compute_network.vpc.id  project       = var.project  # enable_private_ip_google_access = true  # 필요시 활성화  }  # GKE용 서비스 계정 (노드용)  resource "google_service_account" "gke_node_sa" {  account_id   = "${var.cluster_name}-node-sa"  display_name = "GKE Node service account for ${var.cluster_name}" <br> project      = var.project <br> } <br> # 필수 IAM 바인딩 (노드 서비스 계정에 필요한 최소 권한 — 필요에 따라 조정) <br> resource "google_project_iam_member" "node_sa_node_role" { <br> project = var.project <br> role    = "roles/container.nodeServiceAccount" <br> member  = "serviceAccount:${google_service_account.gke_node_sa.email}"  }  resource "google_project_iam_member" "node_sa_compute_admin" {  project = var.project  role    = "roles/compute.instanceAdmin.v1"  member  = "serviceAccount:${google_service_account.gke_node_sa.email}" <br> } <br> resource "google_project_iam_member" "node_sa_logging" { <br> project = var.project <br> role    = "roles/logging.logWriter" <br> member  = "serviceAccount:${google_service_account.gke_node_sa.email}"  }  resource "google_project_iam_member" "node_sa_monitoring" {  project = var.project  role    = "roles/monitoring.metricWriter"  member  = "serviceAccount:${google_service_account.gke_node_sa.email}" <br> } <br> # GKE 클러스터 (Regional, VPC-native (alias IP) 구성) <br> resource "google_container_cluster" "primary" { <br> name     = var.cluster_name <br> project  = var.project <br> location = var.region # regional cluster <br> #   # Use VPC-native (alias IP) <br> #   ip_allocation_policy { <br> #     use_ip_aliases = true <br> #   } <br> network    = google_compute_network.vpc.self_link <br> subnetwork = google_compute_subnetwork.subnet.self_link <br> # 기본 node pool을 제거하고 별도 node pool을 생성 (더 유연) <br> remove_default_node_pool = true <br> initial_node_count       = 1 <br> # Kubernetes version을 변수로 정할 수 있게 함 (빈 값이면 GCP 기본) <br> min_master_version = var.master_version != "" ? var.master_version : null <br> # 기본 설정: Logging/Monitoring 활성화 <br> logging_service    = "logging.googleapis.com/kubernetes" <br> monitoring_service = "monitoring.googleapis.com/kubernetes" <br> # 기본적으로 private cluster 원하면 추가 설정 필요 (여기선 public endpoint 예) <br> # private_cluster_config { ... } <br> #depends_on = [for s in values(google_project_service.enable_services) : s] <br> depends_on = [ <br> google_project_service.enable_services <br> ] <br> } <br> # 별도 Node Pool (관리형 Node Pool) <br> resource "google_container_node_pool" "primary_nodes" { <br> name     = "${var.cluster_name}-nodepool"  project  = var.project  location = var.region  cluster  = google_container_cluster.primary.name  node_count = var.node_count  node_config {  machine_type = var.machine_type  oauth_scopes = [  "https://www.googleapis.com/auth/cloud-platform",  ]  service_account = google_service_account.gke_node_sa.email  disk_size_gb  = 50   # ← 기본 100GB → 50GB로 변경  disk_type     = "pd-ssd"  # Optional: metadata 아래에 startup-script 등 추가 가능  # metadata = { "disable-legacy-endpoints" = "true" }  }  management {  auto_repair  = true  auto_upgrade = true  }  upgrade_settings {  max_surge       = 1  max_unavailable = 0  }  depends_on = [  google_container_cluster.primary,  google_project_iam_member.node_sa_node_role,  ]  } |

- variables.tf

| [ch05/5.5/variables.tf]                                                                                                                               |                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ----------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1  2  3  4  5  6  7  8  9  10  11  12  13  14  15  16  17  18  19  20  21  22  23  24  25  26  27  28  29  30  31  32  33  34  35  36  37  38  39  40 | variable "project" {  description = "GCP project id"  type        = string  }  variable "region" {  description = "GCP region for the cluster (regional cluster)"  type        = string  default     = "asia-northeast3" # 예: 서울은 asia-northeast3 (원하시면 변경)  }  variable "cluster_name" {  description = "GKE cluster name"  type        = string  default     = "my-gke-cluster"  }  variable "subnet_cidr" {  description = "CIDR for the subnetwork"  type        = string  default     = "10.10.0.0/20"  }  variable "machine_type" {  description = "Node machine type"  type        = string  default     = "e2-medium"  }  variable "node_count" {  description = "Initial node count for the node pool"  type        = number  default     = 2  }  variable "master_version" {  description = "GKE control plane version (empty for default/latest)"  type        = string  default     = ""  } |

- outputs.tf

| [ch05/5.5/outputs.tf]                                             |                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1  2  3  4  5  6  7  8  9  10  11  12  13  14  15  16  17  18  19 | output "cluster_name" {  value = google_container_cluster.primary.name  }  output "cluster_endpoint" {  value = google_container_cluster.primary.endpoint  }  output "cluster_ca_certificate" {  value = google_container_cluster.primary.master_auth[0].cluster_ca_certificate  }  output "node_pool_name" {  value = google_container_node_pool.primary_nodes.name  }  output "node_service_account" {  value = google_service_account.gke_node_sa.email  } |

### 5.5.2 실행

```
##################
# 1. gcloud 설치
ubuntu@k8s-worker3:~$ curl -O https://dl.google.com/dl/cloudsdk/channels/rapid/downloads/google-cloud-cli-460.0.0-linux-x86_64.tar.gz
ubuntu@k8s-worker3:~$ tar -xf google-cloud-cli-460.0.0-linux-x86_64.tar.gz
ubuntu@k8s-worker3:~$ ./google-cloud-sdk/install.sh
ubuntu@k8s-worker3:~$ source ~/.bashrc
ubuntu@k8s-worker3:~$ which gcloud
/home/ubuntu/google-cloud-sdk/bin/gcloud

#################
# 2. gcloud 인증
ubuntu@k8s-worker3:~$ gcloud auth application-default login --no-launch-browser
ubuntu@k8s-worker3:~$ gcloud config set project cloud-05-470805  # {{ 프로젝트 ID }}
ubuntu@k8s-worker3:~$ gcloud config set compute/region asia-northeast3
ubuntu@k8s-worker3:~$ gcloud config set compute/zone asia-northeast3-c

##########################
# 3. Terraform 초기화/적용
ubuntu@k8s-worker3:~/dev/workspace/cloud/tf/ch05/5.5$ terraform init
ubuntu@k8s-worker3:~/dev/workspace/cloud/tf/ch05/5.5$ terraform plan
ubuntu@k8s-worker3:~/dev/workspace/cloud/tf/ch05/5.5$ terraform apply
...(생략)...
Apply complete! Resources: 16 added, 0 changed, 0 destroyed.

Outputs:

cluster_ca_certificate = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSUVMVENDQXBXZ0F3SUJBZ0lSQVBTaVRkbURWNU5aVWNtWUFUd1FoM013RFFZSktvWklodmNOQVFFTEJRQXcKTHpFdE1Dc0dBMVVFQXhNa056UTJZbVV3WVdRdE5qZ3hZeTAwTVRZd0xUZ3dOelF0WVRJek1qa3dOREl6WlRKaQpNQ0FYRFRJMU1URXlOREF6TVRVME9Gb1lEekl3TlRVeE1URTNNRFF4TlRRNFdqQXZNUzB3S3dZRFZRUURFeVEzCk5EWmlaVEJoWkMwMk9ERmpMVFF4TmpBdE9EQTNOQzFoTWpNeU9UQTBNak5sTW1Jd2dnR2lNQTBHQ1NxR1NJYjMKRFFFQkFRVUFBNElCandBd2dnR0tBb0lCZ1FEYTZ3STgzSUdKS2pHT1hoUUhtbWxQNWQ2VHhsRFlkbW5LNE1ITApId2NYa0crWEFXSmRwbEVRTjZ0ajBWTnlySXFZVzF3V1F4QlpwbG1Ccll6c3ErVzUwV2FDNStWczRMSTh0ZjRwCnFlMUZTV1kxL1YzamRIMUQ3WG4wNUl1TlZtYU1sTm00djVMQ3I4THFRNXF0OXUzcVBhM3dHVHVGeVlkb0RjYjcKUTJueWdzMlA3NjVLNkF3bjJrT3BQY0Q2Nkk3NzUzV2lFcXJlSlVHS3lhUDY1d3UramgxbTBkM0dTYTNUTllXWQo2NGZ5K2Nqd1c1YVRaV0FBbng4cDIrd3k0MGZlNFN6V0J5c1FhTHVFMmJpVy9CbmxjM3NjVmRGRVJDZEpSZ00vCkFRV1B2WUdHV2xJSCs4b0UxRGFaaHhrSG5ZdDBPSENPaTJJTWtUN05oejhYN3IxeTQ5YTBPZ0swTVl0Z01sV0EKOC9xTXc2aHA0TXJSbVpKT1BHSmlpYmc1NkZVWENtdDJBVG5BVEZNSXdaTzIwT2dsNlBJdjdsc01DUTJBelVWZgpNM0hMeGs1eWVHSGI1RllIVE0zVVVEc0cxUVFMa0lyejk0c2Q4K1NYcVphbEhaaStyZUpTK1ZUMHlpVnNQeFpMCjR1ODdwcEpCY01CZHI2azgzclFQL1M5bk84Y0NBd0VBQWFOQ01FQXdEZ1lEVlIwUEFRSC9CQVFEQWdJRU1BOEcKQTFVZEV3RUIvd1FGTUFNQkFmOHdIUVlEVlIwT0JCWUVGTUpGNGsvdEpiTEdpYVFIelBDMmlZcjlaZHRyTUEwRwpDU3FHU0liM0RRRUJDd1VBQTRJQmdRREV3TS9mVUt1SXZlSGVtWWJvTi9oWTVVUlkzNjltWVNydGRSL3BuVEFDCkRaaUxQTHJCeWNreU1tZkZmc1pFTVhTdXdmN2ZQU2FBNlJ3SXcrWmtpNXU3NlZxcWhyWmZqc1FzM1pSVjdxb20KSHZmZ0YreDB1REs3MmI1Yzk5N2pPZUFnTjcxRmQyNmgvWGpNMm14WEdybUIvUmVzK0sxVFNMTy9EUGc3UVJVcwpNZnBRWXRzY0VXM2dXL0FubUgxZk5tQkxGbzVDYmZ5TWIveW9kNzM3Y3A0QUpEeml3b28xcFVKbVJwUUNkU2NvCktvMjJHN3JiRTY5b0dBenBSNjh6UCtIeVovQW9rZ3FLZG5rV0NuV0tRTDlPZFk4UzJ5Rm9hSVlZZUJPbXZ4cE8KTlduOEE2VStWYVcwbW11azVxYURRNStPdkpUSml2UkFkRjlXTmhyU3BZRkJvTWkwLzhXaGdtOVQ2akFReTk5VQpNc3hTbU5OMUQ5T3d1cDhlZjhHdXMzQjZqVDlrdW5yV1Z4SlRBZWlUTm5IUDUvUjBYcVUzOG56RzBUVEJ6SDRPCnM1b1BkV0l4YnpWOXdqZi94YSt4RnZoeksycnZ1eTNOZENBK1pnK3N2dXR5Ty9wK0lMc2tOWjRBejhKZitINVMKZHg5VS9BbUxYTStkaEVtZmZkN055WVU9Ci0tLS0tRU5EIENFUlRJRklDQVRFLS0tLS0K"
cluster_endpoint = "34.47.76.110"
cluster_name = "my-gke-cluster"
node_pool_name = "my-gke-cluster-nodepool"
node_service_account = "my-gke-cluster-node-sa@cloud-05-470805.iam.gserviceaccount.com"

##########################
# 4. 클러스터 인증 정보 가져오기
# cloudshell 터미널에서 아래와 같이 수행한다.
[kshelp11@my-standard-cluster ~]$ gcloud container clusters get-credentials my-gke-cluster --region asia-northeast3 --project cloud-05-470805
Fetching cluster endpoint and auth data.
kubeconfig entry generated for my-gke-cluster.

[kshelp11@my-gke-cluster ~]$ kubectl get nodes
NAME                                                  STATUS   ROLES    AGE     VERSION
gke-my-gke-cluster-my-gke-cluster-nod-39670ab3-dz1k   Ready    <none>   4m9s    v1.33.5-gke.1201000
gke-my-gke-cluster-my-gke-cluster-nod-39670ab3-k53q   Ready    <none>   4m5s    v1.33.5-gke.1201000
gke-my-gke-cluster-my-gke-cluster-nod-d2ee15ec-1db9   Ready    <none>   4m11s   v1.33.5-gke.1201000
gke-my-gke-cluster-my-gke-cluster-nod-d2ee15ec-tv8d   Ready    <none>   4m13s   v1.33.5-gke.1201000
gke-my-gke-cluster-my-gke-cluster-nod-ffffe0dc-2lfx   Ready    <none>   4m9s    v1.33.5-gke.1201000
gke-my-gke-cluster-my-gke-cluster-nod-ffffe0dc-h7l4   Ready    <none>   3m59s   v1.33.5-gke.1201000
```

![](images/ch05/image72.png)

```
#########
# 5. 삭제
ubuntu@k8s-worker3:~/dev/workspace/cloud/tf/ch05/5.5$ terraform destroy
...(생략)...
google_compute_network.vpc: Still destroying... [id=projects/cloud-05-470805/global/networks/my-gke-cluster-vpc, 00m30s elapsed]
google_compute_network.vpc: Destruction complete after 32s

Destroy complete! Resources: 16 destroyed.
```

## 5.6 AWS EKS + Argo CD 기반 3계층(Web-WAS-DB) 구성

5.4(EC2 기반)와 같은 요청 흐름을 유지하면서 web·was 서버를 **Amazon EKS 관리형 노드 그룹**으로 바꾸고, 애플리케이션 배포는 **Argo CD(GitOps)** 로 한다. 테라폼은 인프라와 Argo CD까지만 만들고, web·was 앱은 Git 저장소의 매니페스트(`gitops/`)를 Argo CD가 클러스터에 동기화한다. web·was 컨테이너 이미지는 **Amazon ECR**(`<env>-web`, `<env>-was`)에 두고 노드가 ECR에서 내려받는다.

같은 코드를 **dev, stg, prod 환경별로** 배포할 수 있다. 환경마다 State를 워크스페이스로 따로 두고, 계정 안에서 고유해야 하는 이름에 `<env>-` 접두사를 붙인다([환경 구분](#환경-구분-dev--stg--prod) 참고). 별도의 사전 인프라(State 버킷, 배포 사용자·역할) 없이 AWS 자격 증명만 있으면 실행할 수 있다.

![EKS + Argo CD 구성도](images/architecture-eks-argocd.png)

그림 5-6. 실습 구성도 (EKS 클러스터: web·was 노드 그룹, Argo CD가 Git 저장소의 매니페스트를 web·was에 동기화, 노드는 Amazon ECR에서 컨테이너 이미지를 내려받음)

요청 흐름은 다음과 같다. 5.4와 달라진 부분은 서버가 노드 그룹이 되고 대상 그룹이 노드의 NodePort로 보낸다는 점뿐이다.

```txt
사용자 ─ http://<web-lb DNS>          (실제 이름은 dev-web-lb, dev-web-tg처럼 <env>- 접두사가 붙는다)
   │
   ▼
ALB web-lb (인터넷 경계, public-subnet-a/b) ── web-tg (HTTP:30080, /healthz)
   │
   ▼
web 노드 그룹 (web-subnet-a/b, web-sg) :30080 → web(nginx) 파드 2개 (이미지: ECR <env>-web)  NGINX :80 → was.cloud.local:5000
   │
   ▼
NLB was-lb (내부, was-subnet-a/b, TCP:5000) ── was-tg (TCP:30500)
   │
   ▼
was 노드 그룹 (was-subnet-a/b, was-sg) :30500 → was(flask) 파드 2개 (이미지: ECR <env>-was)  Flask :5000
   ├──▶ db.cloud.local     → RDS MySQL :3306 (db-subnet-a 기본 / db-subnet-b 대기)
   └──▶ redis.cloud.local  → ElastiCache Redis OSS :6379 (db-subnet-a, TLS)
```

배포 흐름(GitOps)과 관리 접속:

```txt
Developer ─git push─▶ Git Repository (gitops/: web·was 매니페스트)
                            ▲
                            │ ① Git Pull (was 노드 → NAT 게이트웨이 → IGW)
Argo CD (argocd 네임스페이스, was-subnet-a의 was 노드)
   └─ ② Sync (자동, prune·selfHeal) ─▶ web·was Deployment / Service (양쪽 AZ)

Developer ─docker push─▶ Amazon ECR <env>-web, <env>-was (리전 서비스, VPC 밖)   scripts/push-images.sh
                            ▲
                            │ ③ Image Pull (web·was 노드 → NAT 게이트웨이 → IGW)
web·was 노드 (kubelet) ─────┘   노드 IAM 역할의 AmazonEC2ContainerRegistryReadOnly로 인증

노드 kubelet ─443─▶ EKS API 프라이빗 엔드포인트 (컨트롤 플레인은 AWS 관리형 VPC)
내 PC ─SSH─▶ bastion 10.0.0.10 (public-subnet-a) ─kubectl─▶ EKS API (프라이빗 엔드포인트)
                                              └SSH(ProxyJump)─▶ 노드
```

### 5.6.1 구성도와 코드

| 구성도                                                               | 코드                                                                                                                                                                   | 파일                                 |
| -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------ |
| VPC 10.0.0.0/16, AZ 2a·2c, 서브넷 8개 (public·web·was·db × a/b) | `local.subnets`                                                                                                                                                      | network.tf                           |
| Internet gateway, NAT gateway × 2 (public-subnet-a/b)               | AZ마다 NAT, 프라이빗 라우팅 테이블 `private-rt-a/b`                                                                                                                  | network.tf                           |
| bastion (kubectl) 10.0.0.10                                          | kubectl·kubeconfig 설치, EKS 액세스 항목(클러스터 관리자)                                                                                                             | bastion.tf, iam.tf, eks.tf           |
| EKS Cluster `<env>-myeks`                                          | 컨트롤 플레인 ENI는 web/was 서브넷, 엔드포인트 프라이빗+퍼블릭(`admin_cidr`)                                                                                         | eks.tf, iam.tf                       |
| node group: web (web-a/b, :30080)                                    | `aws_eks_node_group.this["web"]` 노드 2대, web-sg, 레이블 `tier=web`                                                                                               | eks.tf, security.tf                  |
| node group: was (was-a/b, :30500)                                    | `aws_eks_node_group.this["was"]` 노드 2대, was-sg, 레이블 `tier=was`                                                                                               | eks.tf, security.tf                  |
| ALB (web-lb) → :30080                                               | web-tg 대상은 web 노드 그룹의 ASG                                                                                                                                      | web_lb.tf                            |
| NLB (was-lb) → :30500                                               | was-tg 대상은 was 노드 그룹의 ASG, `was.cloud.local`                                                                                                                 | was_lb.tf                            |
| RDS (db-a 기본 / db-b 대기)                                          | `db_multi_az = true`(기본), `db.cloud.local`                                                                                                                       | rds.tf                               |
| Redis (db-a)                                                         | ElastiCache Redis OSS, TLS, `redis.cloud.local`                                                                                                                      | elasticache.tf                       |
| -                                                                    | Route 53 프라이빗 영역 `cloud.local`                                                                                                                                 | dns.tf                               |
| ArgoCD (was-a)                                                       | Helm 차트 `argo-cd`. 모든 파드를 `tier=was` + AZ a 노드에 배치. dex·notifications 끔                                                                              | argocd.tf                            |
| ① Git Pull (NAT GW 경유)                                            | 노드의 기존 경로(프라이빗 서브넷 → NAT → IGW). 보안 그룹·라우팅 추가 없음                                                                                           | -                                    |
| ② Sync                                                              | Helm 차트 `argocd-apps`로 Application `web-was` 생성. 자동 동기화(`prune`, `selfHeal`)                                                                         | argocd.tf                            |
| Amazon ECR                                                           | 리포지토리 `<env>-web`, `<env>-was` (태그 변경 불가, push 시 스캔, 수명 주기 정책). 첫 apply 때 이미지 빌드·push                                                  | ecr.tf, app/, scripts/push-images.sh |
| docker push                                                          | app/<앱>/Dockerfile을 linux/amd64로 빌드해 push. 태그는 gitops/<앱>.yaml의 `image: <앱>:<태그>`                                                                      | scripts/push-images.sh               |
| ③ Image Pull (NAT GW 경유)                                          | 노드 역할의 `AmazonEC2ContainerRegistryReadOnly`로 인증(`imagePullSecrets` 불필요). Application이 kustomize `images`로 이름 `web`·`was`를 ECR 주소로 바꾼다 | iam.tf, argocd.tf                    |
| Git Repository (k8s manifests)                                       | nginx·flask Deployment / Service, NGINX 설정(kustomize)                                                                                                               | gitops/                              |
| -                                                                    | DB·사용자·테이블 생성 Job `db-init` (암호를 Git에 올리지 않도록 테라폼이 관리)                                                                                     | db_init.tf                           |

테라폼과 Argo CD는 같은 리소스를 함께 관리하지 않는다.

- **테라폼**: 인프라(ECR 포함) + Argo CD 설치·Application + Secret·Job `db-init` + 첫 이미지 push
- **Argo CD**: web·was Deployment / Service, ConfigMap `web-nginx-<해시>` (gitops/)

설계 메모

- **로드 밸런서는 5.4처럼 테라폼이 만든다.** AWS Load Balancer Controller를 쓰지 않으므로 State 밖에서 생기는 AWS 리소스가 없고, `terraform destroy` 한 번으로 모두 지워진다.
- **NodePort는 테라폼 변수가 기준이다.** 대상 그룹 포트·보안 그룹과 맞물리므로 Application의 kustomize 패치로 `web_node_port`(30080)·`was_node_port`(30500)를 gitops/ Service에 덮어쓴다.
- **노드에 계층 보안 그룹을 붙인다.** 시작 템플릿으로 노드에 `[클러스터 보안 그룹, web-sg | was-sg]`를 지정한다. VPC CNI는 파드 IP를 노드 ENI에 할당하므로 was 파드의 트래픽도 was-sg로 식별되어 mysql-sg·redis-sg 규칙(소스 was-sg, bastion-sg)이 5.4와 똑같이 적용된다.
- **파드도 `*.cloud.local`을 그대로 쓴다.** CoreDNS가 VPC DNS로 전달하므로 Route 53 프라이빗 호스팅 영역이 조회된다. 학습자료의 Flask 앱(mywas2)과 NGINX 설정을 고치지 않고 사용한다.
- 노드 IP는 서브넷에서 자동 할당된다(5.4의 고정 IP `.10`은 노드 그룹에서 지정할 수 없다).
- **컨테이너 이미지는 ECR에 둔다.** was 이미지(app/was/Dockerfile)에 Flask 패키지와 앱 소스(mywas2, 커밋 고정)를 미리 넣어 두었다. 예전처럼 파드가 뜰 때마다 pip install·git clone을 하지 않으므로 바로 시작한다. web 이미지는 `nginx:1.28` 그대로이고, NGINX 설정은 ConfigMap(gitops/default.conf)으로 넣는다.
- **ECR 주소는 Git에 적지 않는다.** 주소(`<계정 ID>.dkr.ecr.<리전>.amazonaws.com/<env>-web`)는 계정·환경마다 다르다. gitops/에는 `image: web:1.0.0`처럼 이름과 태그만 적고, Application의 kustomize `images`가 이름을 ECR 주소로 바꾼다. 태그는 Git 값이 그대로 쓰이므로 배포는 여전히 GitOps(태그 변경 → push)로 한다.
- **태그는 바꿀 수 없다(IMMUTABLE).** 같은 태그로 다른 이미지를 덮어쓰면 Argo CD가 변경을 알 수 없으므로 막아 둔다. 앱을 바꾸면 반드시 태그를 올린다.
- 이미지 Pull은 NAT 게이트웨이를 거친다. 트래픽이 많으면 ECR VPC 엔드포인트(`ecr.api`, `ecr.dkr`, S3 게이트웨이)를 두어 NAT 비용을 줄일 수 있다.

### 5.6.2 환경 구분 (dev · stg · prod)

한 AWS 계정 안에서 `var.env`로 환경을 나눈다.

| 항목                 | 내용                                                                                | 파일                |
| -------------------- | ----------------------------------------------------------------------------------- | ------------------- |
| `env`              | `dev`(기본) / `stg` / `prod`. 그 밖의 값은 validation 오류                    | variables.tf        |
| 이름 접두사          | 계정(리전)에서 고유해야 하는 이름에만 붙인다                                        | env.tf 외           |
| `Environment` 태그 | 모든 리소스에 `Environment = <env>` (default_tags, 노드 시작 템플릿)              | versions.tf, eks.tf |
| State                | 로컬. 워크스페이스 `<env>`를 쓰면 `terraform.tfstate.d/<env>/terraform.tfstate` | versions.tf         |

이름이 바뀌는 리소스 (`env = dev`일 때):

| 리소스                               | 이름                                                                                                           |
| ------------------------------------ | -------------------------------------------------------------------------------------------------------------- |
| EKS 클러스터                         | `dev-myeks`                                                                                                  |
| IAM 역할·인스턴스 프로파일          | `dev-myeks-cluster-role`, `dev-myeks-node-role`, `dev-myeks-bastion-role`, `dev-myeks-bastion-profile` |
| 시작 템플릿                          | `dev-web-node`, `dev-was-node`                                                                             |
| RDS (서브넷 그룹·식별자)            | `dev-mysql`                                                                                                  |
| ElastiCache (서브넷 그룹·복제 그룹) | `dev-redis`                                                                                                  |
| 로드 밸런서·대상 그룹               | `dev-web-lb`, `dev-web-tg`, `dev-was-lb`, `dev-was-tg`                                                 |
| ECR 리포지토리                       | `dev-web`, `dev-was`                                                                                       |

VPC(`mynet`), 서브넷, 보안 그룹, Route 53 프라이빗 영역(`cloud.local`), 쿠버네티스 리소스는 환경마다 별도 VPC·클러스터에 생기므로 이름을 바꾸지 않았다. 콘솔에서는 `Environment` 태그로 구분한다. 서브넷 CIDR(10.0.0.0/16)과 bastion IP(10.0.0.10)도 환경마다 같다(VPC 간 연결이 없으므로 겹쳐도 된다).

### 5.6.3 환경별 배포 사용자 (IAM)

5.6.2의 환경(dev, stg, prod)마다 배포할 IAM 사용자와 배포 역할을 만든다(deployers.tf). 환경은 5.6.2와 같이 이름 접두사와 `Environment` 태그로 나눈다.

| 환경 | 사용자                              | 배포 역할            | 권한 경계            | State 키 (S3 백엔드용)              |
| ---- | ----------------------------------- | -------------------- | -------------------- | ----------------------------------- |
| dev  | dev (**AdministratorAccess**) | `tf-deployer-dev`  | `tf-boundary-dev`  | `ch05/5.6/dev/terraform.tfstate`  |
| stg  | stg                                 | `tf-deployer-stg`  | `tf-boundary-stg`  | `ch05/5.6/stg/terraform.tfstate`  |
| prod | prod                                | `tf-deployer-prod` | `tf-boundary-prod` | `ch05/5.6/prod/terraform.tfstate` |

#### 1) 구조

```
dev   ──AssumeRole──▶ tf-deployer-dev ──terraform apply──▶ 5.6 (env=dev)
 (자기 역할을 맡는 권한만 있음)   │
                                 ├─ EC2/VPC, EKS, RDS, ElastiCache, ELB, Auto Scaling: ap-northeast-2에서만
                                 ├─ Route 53
                                 ├─ IAM: dev-* 역할·인스턴스 프로파일만, 권한 경계 tf-boundary-dev를 붙일 때만
                                 ├─ S3: State 버킷의 ch05/5.6/dev/* 만
                                 └─ Deny: Environment 태그가 dev가 아닌 리소스, dev가 아닌 태그로 생성
```

| deployers.tf 항목 | 내용                                                                                                                   |
| ----------------- | ---------------------------------------------------------------------------------------------------------------------- |
| 1) State 버킷     | `tfstate-<계정 ID>-<리전>` (버전 관리, 암호화, 퍼블릭 차단, TLS 강제)                                                |
| 2) 정책           | 배포 역할 정책 `tf-deployer-<env>`, 권한 경계 `tf-boundary-<env>`                                                  |
| 3) 배포 역할      | `tf-deployer-<env>`. 신뢰 정책은 해당 사용자만 허용(옵션: MFA 필수)                                                  |
| 4) 사용자         | dev·stg·prod와 자기 배포 역할을 맡는 인라인 정책. `admin = true`인 사용자(기본: `dev`)에 `AdministratorAccess` |
| 5) 콘솔 로그인    | 초기 암호(첫 로그인 때 변경), 암호 변경 권한 `IAMUserChangePassword` (실습용, `console_access = false`로 끔)       |

**권한 경계를 쓰는 이유**: 배포 역할은 5.6의 EKS·노드·bastion 역할을 만들어야 하므로 IAM 역할 생성 권한이 필요하다. 제한이 없으면 관리자 권한을 가진 `dev-x` 역할을 만들어 EC2에 붙이는 방식으로 배포 역할 자신보다 큰 권한을 얻을 수 있다. 그래서 역할은 `tf-boundary-<env>`를 붙일 때만 만들 수 있게 하고, 경계를 떼어 내는 동작(`DeleteRolePermissionsBoundary`)은 막았다.

#### 2) 어느 워크스페이스에서 만드나

사용자·역할·State 버킷은 계정에 하나씩만 있어야 한다. 그래서 **`env`가 `deployers_env`(기본 `dev`)와 같은 워크스페이스에서만** 세 환경 것을 한꺼번에 만든다. stg·prod 워크스페이스에서는 아무것도 만들지 않고, 관련 출력은 비어 있다.

| 변수                     | 기본값                                                | 설명                                                                    |
| ------------------------ | ----------------------------------------------------- | ----------------------------------------------------------------------- |
| `deployers_env`        | `"dev"`                                             | 사용자·역할·버킷을 관리할 환경. `null`이면 만들지 않는다            |
| `environments`         | `dev = dev (admin)`, `stg = stg`, `prod = prod` | 환경 => `user`, `require_mfa`, `admin`                            |
| `console_access`       | `true`                                              | 콘솔 초기 암호 생성 (State에 평문으로 남는다)                           |
| `state_bucket_name`    | `null` → `tfstate-<계정 ID>-<리전>`              | State 버킷 이름 (전 세계에서 고유)                                      |
| `state_key_prefix`     | `"ch05/5.6"`                                        | 배포 역할이 접근할 수 있는 State 키 접두사                              |
| `max_session_duration` | `14400`                                             | 배포 역할 세션 최대 시간(초). EKS 생성·삭제가 오래 걸려 1시간보다 길게 |

이 리소스는 별칭 프로바이더 `aws.account`로 만든다(versions.tf). 기본 프로바이더로 만들면 `Environment = dev` 태그가 붙어, stg·prod 배포 역할이 가드레일(Deny)에 막혀 State 버킷과 권한 경계를 읽지 못한다.

#### 3) 관리자: 사용자·역할 만들기

따로 실행하는 명령은 없다. [5.6.4 실행](#564-실행)에서 dev 워크스페이스를 apply하면 인프라와 함께 만들어진다. dev 워크스페이스는 IAM 사용자 생성을 포함하므로 **관리자 자격 증명**으로 apply한다(처음에는 계정의 기존 관리자, 이후에는 사용자 `dev`도 가능). `tf-deployer-dev` 역할에는 `iam:CreateUser` 권한이 없다.

apply가 끝나면 dev 워크스페이스에서 확인한다.

```bash
terraform output deployers   # 환경별 사용자·배포 역할·권한 경계
```

액세스 키는 State에 secret이 평문으로 남지 않도록 **테라폼 밖에서** 발급해 각 사용자에게 안전한 경로로 전달한다.

```bash
aws iam create-access-key --user-name dev   # stg, prod도 같은 방법으로
```

#### 4) 사용자: AWS CLI 프로필과 권한

사용자는 두 가지 프로필을 쓴다. 사용자 자격 증명으로 직접 작업하는 **사용자 프로필**과, 배포 역할을 맡는 **배포 역할 프로필**이다.

| 프로필                           | 자격 증명                                        | 권한                                                                                      |
| -------------------------------- | ------------------------------------------------ | ----------------------------------------------------------------------------------------- |
| `[dev]`, `[stg]`, `[prod]` | IAM 사용자의 액세스 키 (`~/.aws/credentials`)  | 자기 배포 역할을 맡는(AssumeRole) 권한만. `admin = true`면 `AdministratorAccess` 추가 |
| `[profile <env>-deployer]`     | 배포 역할 `tf-deployer-<env>`의 임시 자격 증명 | (1) 구조의 제한(리전, `<env>-*` IAM 이름, `Environment` 태그 가드레일, 권한 경계)     |

`~/.aws/credentials` (발급받은 액세스 키):

```ini
[dev]
aws_access_key_id     = AKIA...
aws_secret_access_key = ...
```

`~/.aws/config` (dev 워크스페이스에서 `terraform output -raw aws_config` 출력 중 자기 환경 부분):

```ini
[profile dev-deployer]
role_arn         = arn:aws:iam::<계정 ID>:role/tf-deployer-dev
source_profile   = dev
region           = ap-northeast-2
duration_seconds = 14400
```

사용자 이름과 환경 이름이 같으므로(`dev`) 사용자 프로필은 `[dev]`, 배포 역할 프로필은 `[profile dev-deployer]`로 이름을 나눈다. 둘을 같은 이름으로 두면 `source_profile`이 자기 자신을 가리켜 AWS CLI가 오류를 낸다.

```bash
aws sts get-caller-identity --profile dev            # .../user/dev
aws sts get-caller-identity --profile dev-deployer   # .../assumed-role/tf-deployer-dev/...
```

**dev 사용자의 관리자 권한**: 기본값에서 사용자 `dev`에는 AWS 관리형 정책 `AdministratorAccess`를 직접 붙인다(`environments`의 `admin = true`).

```hcl
environments = {
  dev  = { user = "dev", admin = true }   # false로 바꾸거나 빼면 관리자 권한 제거
  stg  = { user = "stg" }
  prod = { user = "prod" }
}
```

- 사용자 자격 증명에 직접 붙으므로 역할 전환 없이 `--profile dev`나 콘솔 로그인 직후부터 계정 전체를 다룰 수 있다.
- (1) 구조의 제한은 **배포 역할에만** 적용된다. `--profile dev`로 작업하면 stg·prod 리소스와 deployers.tf가 만든 사용자·역할·State 버킷도 변경할 수 있다. 제한된 권한으로 작업하려면 `--profile dev-deployer`를 쓴다.
- stg·prod 사용자는 관리자 권한이 없으므로 사용자 프로필로는 배포 역할을 맡는 일만 할 수 있다. 작업은 `<env>-deployer` 프로필로 한다.

#### 5) 콘솔 로그인 (실습용)

관리자가 dev 워크스페이스에서 다음을 확인해 사용자에게 전달한다. 초기 암호는 `sensitive` 출력이라 `-json`을 붙여야 보인다.

```bash
terraform workspace select dev
ACCOUNT_ID=$(terraform output -raw account_id)
echo "로그인 주소: https://$ACCOUNT_ID.signin.aws.amazon.com/console"
terraform output -json initial_passwords | jq -r 'to_entries[] | "\(.key)\t초기 암호: \(.value)"'
terraform output console_switch_role_urls
```

| 전달할 정보     | 확인 방법                                     | 예                                                                                                |
| --------------- | --------------------------------------------- | ------------------------------------------------------------------------------------------------- |
| 로그인 주소     | `terraform output -raw console_signin_url`  | `https://123456789012.signin.aws.amazon.com/console`                                            |
| 계정 ID         | `terraform output -raw account_id`          | `123456789012` (IAM 사용자는 이 코드를 apply한 계정에 만들어진다)                               |
| IAM 사용자 이름 | `terraform output deployers`의 `user`     | `dev`                                                                                           |
| 초기 암호       | `terraform output -json initial_passwords`  | 무작위 20자                                                                                       |
| 역할 전환 주소  | `terraform output console_switch_role_urls` | `https://signin.aws.amazon.com/switchrole?account=...&roleName=tf-deployer-dev&displayName=dev` |

로그인 순서

1. 로그인 주소로 접속해 **IAM 사용자**로 로그인한다(사용자 이름 `dev`, 초기 암호).
2. 첫 로그인 때 새 암호를 정한다.
3. 로그인 직후에는 권한이 없다(관리자인 `dev` 제외). 역할 전환 주소로 접속하거나 오른쪽 위 메뉴 **역할 전환**에서 계정 ID와 역할 `tf-deployer-<env>`를 입력한다.
4. 리전을 **서울(ap-northeast-2)** 로 맞춘다. 다른 리전과 다른 환경(`Environment` 태그) 리소스는 거부된다.

> **주의**: 초기 암호는 State(`terraform.tfstate.d/dev/terraform.tfstate`)에 평문으로 남는다. 사용자가 암호를 바꾸면 `initial_passwords` 값으로는 더 이상 로그인할 수 없다(테라폼은 변경을 감지하지 않는다). 암호를 잊으면 관리자가 `terraform apply -replace='aws_iam_user_login_profile.this["dev"]'`로 새 초기 암호를 만든다.

#### 6) 확인: 다른 환경은 막힌다

```bash
# 사용자 stg가 prod 역할을 맡으려 하면 AccessDenied
aws sts assume-role --role-arn arn:aws:iam::<계정 ID>:role/tf-deployer-prod --role-session-name t --profile stg

# stg 역할로 dev 클러스터 조회 → AccessDenied (Environment=dev 태그)
aws eks describe-cluster --name dev-myeks --profile stg-deployer
```

#### 7) prod에 MFA 요구하기

`terraform.tfvars`:

```hcl
environments = {
  dev  = { user = "dev", admin = true }
  stg  = { user = "stg" }
  prod = { user = "prod", require_mfa = true }
}
```

관리자가 사용자 prod에게 가상 MFA 장치를 등록해 준다. 그다음 사용자 prod의 `[profile prod-deployer]`에 `mfa_serial = arn:aws:iam::<계정 ID>:mfa/<장치 이름>`을 추가하면 실행할 때 MFA 코드를 묻는다.

#### 8) 현재 코드에서 배포 역할로 5.6을 apply할 때의 제약

지금 5.6은 관리자 자격 증명 + 로컬 State(워크스페이스)로 실행하는 구성이다. 배포 역할 `tf-deployer-<env>`로 직접 apply하려면 다음이 더 필요하다.

- 5.6의 IAM 역할(iam.tf)에 `permissions_boundary = tf-boundary-<env>`를 붙인다. 없으면 `iam:CreateRole`이 거부된다.
- 배포 역할 정책에 ECR 권한(`ecr:*`, 리전 조건)을 추가한다(ecr.tf).
- State를 S3 백엔드(`tfstate-<계정 ID>-<리전>`, 키 `ch05/5.6/<env>/terraform.tfstate`)로 옮긴다. 배포 역할은 로컬 State 대신 자기 환경 키에만 접근할 수 있다.

#### 9) 한계: 한 계정 안에서 나누는 방식

- 태그 가드레일은 **`Environment` 태그가 붙은 리소스만** 보호한다. EKS가 대신 만드는 리소스(노드 그룹의 ASG, ENI, 클러스터 보안 그룹)처럼 태그가 없는 리소스는 다른 환경 사용자도 변경할 수 있다.
- `ec2:Describe*` 같은 조회 API는 리소스 단위로 제한할 수 없어 다른 환경 리소스 목록이 보인다.
- 서비스 할당량(VPC 5개, EIP 5개 등)을 세 환경이 함께 쓴다. 세 환경을 동시에 띄우면 NAT용 EIP 6개가 필요해 기본 할당량(5개)을 넘는다.
- 환경을 완전히 격리하려면 AWS Organizations로 **환경별 계정**을 두고, 각 계정에 배포 역할을 만드는 방식이 표준이다.

#### 10) 삭제할 때

dev 워크스페이스를 `terraform destroy`하면 사용자·역할·State 버킷도 함께 지워진다. stg·prod 환경을 먼저 destroy한다. State 버킷에 객체(버전 포함)가 남아 있으면 버킷 삭제가 실패한다.

### 5.6.4 실행

##### 1) 사전 준비

5.6을 apply하기 전에 실습 PC와 AWS 계정에 다음을 준비한다. 처음 한 번만 하면 되고, ⑦의 스크립트로 한 번에 점검할 수 있다.

| 항목               | 왜 필요한가                                                                                              | 단계 |
| ------------------ | -------------------------------------------------------------------------------------------------------- | ---- |
| terraform, aws CLI | terraform 1.10 이상. kubernetes·helm 프로바이더가 `aws eks get-token`으로 클러스터에 인증한다         | ①   |
| 관리자 자격 증명   | VPC·EKS·IAM·RDS·ElastiCache·ELB·Route 53·ECR·S3를 만든다. dev 워크스페이스는 IAM 사용자도 만든다 | ②   |
| Docker (buildx)    | `terraform apply`가 web·was 이미지를 linux/amd64로 빌드해 ECR에 push한다                              | ③   |
| 키 페어 `mykey`  | bastion SSH 접속                                                                                         | ④   |
| terraform.tfvars   | `admin_cidr`(실습 PC 공인 IP), `db_password`                                                         | ⑤   |
| gitops/ 저장소     | Argo CD가 web·was 매니페스트를 가져온다                                                                 | ⑥   |

kubectl은 없어도 된다(확인용).

**① 도구 설치 (Mac, Homebrew)**

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform   # 1.10 이상 (Homebrew 기본 저장소의 terraform은 1.5.7에서 멈춰 있다)
brew install awscli git
brew install kubectl jq                # 선택: 확인용(kubectl), 출력 가공용(jq)
brew install --cask docker             # Docker Desktop (buildx 포함). 설치 후 앱을 실행한다

terraform version                      # Terraform v1.10 이상
aws --version
docker buildx version
```

**② AWS 자격 증명**

**테라폼 밖에서 만든 관리자 IAM 사용자**(예: 계정을 만들 때 준비한 관리자)의 액세스 키를 쓴다. 이 자격 증명으로 만든 EKS 클러스터는 그 사용자에게 클러스터 관리자 권한을 준다(`bootstrap_cluster_creator_admin_permissions`). 그래서 `kubectl`도 같은 자격 증명으로 실행한다.

```bash
aws configure                          # 관리자의 Access Key ID / Secret, 리전 ap-northeast-2, 출력 json
                                       # 이름 있는 프로필을 쓰려면: aws configure --profile <이름> && export AWS_PROFILE=<이름>
aws sts get-caller-identity            # Arn이 관리자 사용자인지 확인 (예: arn:aws:iam::123456789012:user/<관리자>)
```

> **주의: 5.6.3의 사용자(`dev`, `stg`, `prod`)나 배포 역할(`<env>-deployer`) 자격 증명으로 실행하지 않는다.**
>
> - 배포 역할에는 `iam:CreateUser` 권한이 없고 5.6의 역할에 권한 경계도 없어서 apply가 실패한다(5.6.3 (8)).
> - 사용자 `dev`는 테라폼이 관리하는 리소스다(`force_destroy = true`). 그 키로 `terraform destroy`를 실행하면 테라폼이 IAM 사용자부터 지우고, 실행 중인 자격 증명이 사라진다. 나머지 삭제가 `InvalidClientTokenId`로 멈추고 EKS·VPC·RDS가 남는다. 이때는 `unset AWS_PROFILE AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN`으로 관리자 자격 증명으로 돌아간 뒤 destroy를 다시 실행한다.
> - 같은 이름의 IAM 사용자를 미리 손으로 만들어 두면 apply가 `EntityAlreadyExists`로 실패한다. `terraform import 'aws_iam_user.this["dev"]' dev`로 State에 넣거나, 사용자를 지우고 다시 apply한다.
>
> `export AWS_PROFILE=<이름>`은 그 터미널에만 남는다. 프로필이 없는데 설정되어 있으면 모든 aws 명령이 `The config profile (<이름>) could not be found`로 실패하므로 `unset AWS_PROFILE`로 지운다.

**③ Docker 실행 확인**

```bash
docker info >/dev/null && echo "Docker 실행 중"
```

Apple Silicon Mac에서도 노드에 맞게 linux/amd64로 빌드한다. was 이미지의 첫 빌드는 에뮬레이션 때문에 몇 분 걸린다.

**④ 키 페어 `mykey`**

bastion에 SSH로 접속할 때 쓴다(5.4.2 참고). 이미 있으면 건너뛴다. 개인 키(.pem)는 만들 때 한 번만 받을 수 있다.

```bash
aws ec2 describe-key-pairs --key-names mykey --region ap-northeast-2   # 있으면 건너뛴다

mkdir -p ~/keys
aws ec2 create-key-pair --key-name mykey --key-type rsa --region ap-northeast-2 \
  --query KeyMaterial --output text > ~/keys/mykey.pem
chmod 400 ~/keys/mykey.pem
```

**⑤ terraform.tfvars**

```bash
cd ch05/5.6
cp terraform.tfvars.example terraform.tfvars
curl -s https://checkip.amazonaws.com        # 결과/32를 admin_cidr에 넣는다
```

| 변수                                                                | 설명                                                                                        |
| ------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| `key_name`                                                        | ④의 키 페어 이름 (기본 `mykey`)                                                          |
| `admin_cidr`                                                      | 실습 PC 공인 IP/32. bastion SSH와 EKS API 퍼블릭 엔드포인트에 적용. IP가 바뀌면 다시 고친다 |
| `db_password`                                                     | RDS 마스터 암호 (8자 이상, 필수)                                                            |
| `gitops_repo_url`, `gitops_repo_path`, `gitops_repo_revision` | ⑥의 저장소 (기본 `https://github.com/kshelp/tf.git`, `ch05/5.6/gitops`, `main`)      |

`admin_cidr`가 실제 IP와 다르면 테라폼이 EKS API에 접속하지 못해 Argo CD·db-init 단계에서 실패한다. 공유기·네트워크를 바꾸면 IP가 바뀌므로 apply 전에 다시 확인한다.

**⑥ gitops/ 디렉터리 push**

Argo CD는 `gitops_repo_url`의 `gitops_repo_revision` 브랜치에서 `gitops_repo_path`를 읽는다. 이 저장소(`kshelp/tf`)를 그대로 쓰면 `ch05/5.6/gitops`가 이미 들어 있으므로 push만 해 두면 된다. 앱 매니페스트를 별도 저장소로 나누려면 다음처럼 만든다.

```bash
# 예: https://github.com/<계정>/tf-apps.git 저장소의 gitops/ 경로
git clone https://github.com/<계정>/tf-apps.git ~/dev/tf-apps
cp -R ch05/5.6/gitops ~/dev/tf-apps/
cd ~/dev/tf-apps && git add gitops && git commit -m "Add gitops manifests" && git push origin main
cd -

# terraform.tfvars
# gitops_repo_url  = "https://github.com/<계정>/tf-apps.git"
# gitops_repo_path = "gitops"

git ls-remote https://github.com/<계정>/tf-apps.git main   # 인증 없이 조회되면 Argo CD도 읽을 수 있다
```

공개 저장소가 아니면 Argo CD에 저장소 자격 증명을 등록해야 한다([GitOps 주의할 점](#gitops-주의할-점)).

**⑦ 한 번에 점검: [ch05/5.6/scripts/check-prereqs.sh](../ch05/5.6/scripts/check-prereqs.sh)**

①~⑥을 읽기 전용으로 점검한다. 아무것도 만들거나 바꾸지 않는다. `[FAIL]`이 있으면 종료 코드 1을 낸다. 키 페어 이름과 저장소 주소 같은 값은 `terraform.tfvars`에서 읽고, 없으면 변수 기본값을 쓴다.

```bash
cd ch05/5.6
scripts/check-prereqs.sh
```

```
1) 도구
  [OK]   terraform 1.17.2 (>= 1.10)
  [OK]   docker buildx v0.38.1
2) AWS 자격 증명 (AWS_PROFILE=<default>, 리전 ap-northeast-2)
  [OK]   arn:aws:iam::123456789012:user/<관리자>
3) Docker 데몬
  [OK]   실행 중
4) 키 페어
  [OK]   AWS 키 페어 mykey (ap-northeast-2)
  [OK]   로컬 /Users/<사용자>/keys/mykey.pem
5) terraform.tfvars
  [WARN] admin_cidr=203.0.113.10/32, 현재 공인 IP=198.51.100.7/32 (다르면 EKS API·bastion 접속 불가)
6) GitOps 저장소
  [OK]   https://github.com/<계정>/tf-apps.git (main) 접근 가능 — 경로 gitops에 kustomization.yaml이 push되어 있는지 확인

사전 준비 완료
```

| 결과                                    | 조치                                                        |
| --------------------------------------- | ----------------------------------------------------------- |
| `자격 증명 없음 또는 만료`            | ② `aws configure`, 또는 `unset AWS_PROFILE`            |
| `배포 역할로는 5.6을 apply할 수 없다` | ② 관리자 자격 증명으로 바꾼다                              |
| `Docker가 실행 중이 아님`             | Docker Desktop 실행                                         |
| `AWS에 키 페어 mykey 없음`            | ④                                                          |
| `admin_cidr ... 현재 공인 IP ...`     | ⑤ `admin_cidr`를 현재 IP/32로 고친다                     |
| `인증 없이 접근 불가`                 | ⑥ 저장소 주소·브랜치 확인, 비공개 저장소면 자격 증명 등록 |

##### 2) 실행

```bash
> cd ch05/5.6
> cp terraform.tfvars.example terraform.tfvars   # admin_cidr, db_password 수정
> curl -s https://checkip.amazonaws.com
58.235.174.52
> vi terraform.tfvars
# cp terraform.tfvars.example terraform.tfvars
key_name    = "mykey"
admin_cidr  = "58.235.174.52/32" # curl -s https://checkip.amazonaws.com 결과/32
db_password = "rootroot"        # 실습용 RDS 마스터 암호 (8자 이상)

# 비용을 줄이려면
db_multi_az = false

# GitOps (argocd.tf) — Argo CD가 web·was 앱을 가져올 저장소. gitops/ 디렉터리를 먼저 push해 둔다.
gitops_repo_url      = "https://github.com/kshelp/tf.git"
gitops_repo_path     = "ch05/5.6/gitops"
#gitops_repo_url  = "https://github.com/kshelp/tf-apps.git"
#gitops_repo_path = "gitops"
gitops_repo_revision = "main"
argocd_reconciliation_seconds = 60 


> export TF_VAR_env=dev  

# dev | stg | prod (생략하면 dev)
> terraform init
> terraform workspace select -or-create $TF_VAR_env   # 환경별 State 분리 (한 환경만 쓰면 생략 가능)
> terraform plan
> terraform apply -auto-approve                   # 약 20~25분 (EKS 클러스터 ~10분, 노드 그룹, RDS, 이미지 빌드·push)
> terraform output
```

dev 워크스페이스(`deployers_env`)에서는 5.6.3의 배포 사용자·역할·State 버킷도 함께 만들어진다. 액세스 키 발급, CLI 프로필, 콘솔 로그인은 [5.6.3](#563-환경별-배포-사용자-iam)의 (3)~(5)를 따른다.

**환경 바꾸기**: `TF_VAR_env`를 바꾸고 `terraform workspace select -or-create <env>`로 워크스페이스를 바꾼다. State가 워크스페이스마다 따로 있으므로 다른 환경의 리소스에 영향을 주지 않는다. `TF_VAR_env`와 워크스페이스 이름이 다르면 다른 환경의 이름으로 리소스를 만들게 되므로 둘을 항상 같이 바꾼다.

> **State 보관**: State는 실습 PC에만 있고 DB 암호 등 민감 정보가 평문으로 들어 있다(.gitignore로 커밋 제외). 이 파일을 잃으면 `terraform destroy`를 할 수 없으므로 리소스를 모두 지우기 전까지 지우지 않는다. 여러 사람·CI가 함께 쓰려면 원격 백엔드(S3 등)를 versions.tf에 추가한다.

> **EKS 접근 권한**: 클러스터를 만든 IAM 주체(`terraform apply`를 실행한 자격 증명)가 클러스터 관리자 권한을 받는다(`bootstrap_cluster_creator_admin_permissions`). 따라서 `kubectl`도 같은 자격 증명(`AWS_PROFILE`)으로 실행해야 한다. 다른 IAM 주체에도 권한을 주려면 eks.tf에 `aws_eks_access_entry`를 추가한다(bastion 역할이 그 예).

> `admin_cidr`는 bastion SSH와 **EKS API 퍼블릭 엔드포인트** 모두에 적용된다. 테라폼(kubernetes·helm 프로바이더)이 실습 PC에서 클러스터에 접속해 Argo CD와 db-init을 만들므로, 실습 PC의 공인 IP가 바뀌면 `admin_cidr`도 바꿔야 한다.

테라폼은 Job `db-init`이 완료되고 Argo CD 파드가 Ready가 된 뒤 Application을 만든다. web·was 파드는 그 뒤 Argo CD가 배포하므로 `apply`가 끝나고 1~2분 지나면 서비스가 동작한다. 테라폼은 ECR에 이미지를 push한 뒤에 Application을 만든다.

### 5.6.5 확인

```bash
# 1) 브라우저 또는 curl로 접속 → 로그인 화면 (5.4.7 3)
curl -s $(terraform output -raw web_url)/login | head
curl -s $(terraform output -raw web_url)/healthz      # OK

# 2) 대상 그룹 상태: 노드 2대씩 healthy
aws elbv2 describe-target-health --target-group-arn $(aws elbv2 describe-target-groups --names ${TF_VAR_env:-dev}-web-tg --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn $(aws elbv2 describe-target-groups --names ${TF_VAR_env:-dev}-was-tg --query 'TargetGroups[0].TargetGroupArn' --output text)

# 3) 클러스터 (실습 PC에 kubectl이 있거나 bastion에서)
# 실습 PC(Mac)에 kubectl 설치
brew install kubectl
kubectl version --client

$(terraform output -raw kubeconfig_command)
kubectl get nodes -L tier,topology.kubernetes.io/zone
kubectl get pods -o wide
kubectl get deploy web was -o jsonpath='{range .items[*]}{.spec.template.spec.containers[0].image}{"\n"}{end}'   # ECR 이미지
kubectl logs job/db-init

# 5) ECR
terraform output app_images
aws ecr describe-images --repository-name ${TF_VAR_env:-dev}-was --query 'imageDetails[].[imageTags[0],imagePushedAt]' --output table

# 4) Argo CD
kubectl -n argocd get pods -o wide                  # was-subnet-a(AZ a)의 was 노드에 배치
kubectl -n argocd get application                   # SYNC STATUS: Synced, HEALTH STATUS: Healthy
eval "$(terraform output -raw argocd_admin_password_command)"   # admin 초기 암호
eval "$(terraform output -raw argocd_port_forward_command)"     # https://localhost:8080 접속
```

브라우저에서 회원 가입(Register) → 로그인하면 대시보드에 처리한 was 파드 이름(Server Name)이 보인다. 새로 고침해도 로그인이 유지되면 Redis 세션 공유가 동작하는 것이다(5.4.10). was 파드 하나를 지워도(`kubectl delete pod <was 파드>`) 로그인이 유지된다.

bastion에서 확인 (5.4와 동일):

```bash
ssh -i ~/keys/mykey.pem ec2-user@$(terraform output -raw bastion_public_ip)
mysql -h db.cloud.local -u frodo -p -e "SELECT id, username FROM frodo.users;"
kubectl get pods -o wide        # bastion에도 kubeconfig가 설정되어 있다
```

### 5.6.6 어플리케이션 접속 테스트

```bash
cd ~/dev/workspace/tf/ch05/5.6
terraform output -raw web_url
# 예: http://dev-web-lb-1234567890.ap-northeast-2.elb.amazonaws.com

curl -s $(terraform output -raw web_url)/healthz      # OK
```

### 5.6.7 앱 변경 (GitOps)

앱은 `terraform apply` 없이 **gitops/를 고쳐 Git에 push**하면 바뀐다. Argo CD가 최대 `argocd_reconciliation_seconds`(120초) 안에 변경을 감지해 반영한다. 이 장은 애플리케이션 개발자가 따르는 설정과 개발 절차다.

#### 1) 역할 분담

| 담당                | 다루는 것                                                           | 반영 방법                            |
| ------------------- | ------------------------------------------------------------------- | ------------------------------------ |
| 인프라(테라폼)      | VPC, EKS, ECR, RDS, LB, Argo CD 설치·Application, NodePort         | `terraform apply`                  |
| **앱 개발자** | `app/<앱>/Dockerfile`, `gitops/*.yaml`, `gitops/default.conf` | **이미지 push + `git push`** |
| Argo CD             | Git의 gitops/를 클러스터에 맞춤                                     | 자동 (최대 120초)                    |

앱 개발자는 `*.tf`와 `terraform apply`를 쓰지 않는다. 배포 수단은 **Git**과 **ECR** 두 가지다.

#### 2) 처음 한 번 하는 설정

**개발자 PC**

- git, Docker(buildx 포함), AWS CLI, kubectl(배포 결과 확인용)을 설치한다.
- Apple Silicon Mac이어도 이미지는 linux/amd64로 빌드해야 한다. `scripts/push-images.sh`가 알아서 처리한다.

**인프라 담당자에게 받을 권한**

1. **Git 저장소 쓰기 권한**: main에 merge할 수 있어야 한다. main 보호 규칙과 PR 리뷰를 함께 두는 것을 권장한다.
2. **ECR push 권한**: `scripts/setup-ecr-push-access.sh`로 준다. 인프라 담당자가 IAM 관리 권한이 있는 자격 증명으로 실행하면 IAM 그룹 `app-developers`와 정책 `app-developers-ecr-push`를 만들고 개발자를 그룹에 넣는다. 다시 실행해도 안전하다(정책은 새 버전으로 갱신).

   ```bash
   scripts/setup-ecr-push-access.sh -n                    # 정책 JSON만 확인 (AWS 변경 없음)
   scripts/setup-ecr-push-access.sh -u dev1 -u dev2       # dev·stg·prod × web·was에 push 허용
   scripts/setup-ecr-push-access.sh -e dev -a was -u dev1 # dev-was에만
   ```

   | 권한                                                                                                       | 쓰는 곳(push-images.sh)                       | 리소스                   |
   | ---------------------------------------------------------------------------------------------------------- | --------------------------------------------- | ------------------------ |
   | `sts:GetCallerIdentity`                                                                                  | 계정 ID 확인                                  | 권한 불필요(항상 허용)   |
   | `ecr:GetAuthorizationToken`                                                                              | `docker login` 토큰                         | `*` (리소스 지정 불가) |
   | `ecr:DescribeImages`                                                                                     | 같은 태그가 이미 있는지 확인                  | `<env>-<앱>`           |
   | `ecr:BatchCheckLayerAvailability`, `InitiateLayerUpload`, `UploadLayerPart`, `CompleteLayerUpload` | 레이어 업로드                                 | `<env>-<앱>`           |
   | `ecr:PutImage`                                                                                           | 매니페스트(태그) 등록                         | `<env>-<앱>`           |
   | `ecr:BatchGetImage`, `GetDownloadUrlForLayer`                                                          | buildx가 push 중 기존 매니페스트·레이어 조회 | `<env>-<앱>`           |

   리포지토리 생성·삭제, 정책·수명 주기 변경은 주지 않는다(테라폼 ecr.tf 담당). 태그 변경 불가(`IMMUTABLE`)이므로 push 권한이 있어도 기존 태그를 덮어쓸 수 없다.

   **누가 실행하나**: IAM 정책·그룹을 만드는 스크립트이므로 IAM 관리 권한이 있는 인프라 담당자가 실행한다(예: `terraform apply`를 실행하는 관리자 자격 증명, 5.6.3의 사용자 `dev`). 개발자가 이 권한을 가지면 자기에게 어떤 권한이든 줄 수 있으므로, 권한을 **주는 사람**과 **쓰는 사람**을 나눈다. 5.6.3의 배포 역할 `tf-deployer-<env>`는 IAM 권한이 `<env>-*` 역할로 제한되어 있어 실행할 수 없다.

   **개발자 IAM 사용자 만들기** (인프라 담당자)

   `-u`에는 **IAM 사용자 이름**을 넣는다. 스크립트는 사용자를 만들지 않으므로 먼저 만든다.


   ```bash
   # ① 사용자 생성 (콘솔 로그인 없이 CLI용 액세스 키만 쓴다)
   aws iam create-user --user-name dev1 --tags Key=Role,Value=app-developer

   # ② 그룹 app-developers에 추가 → ECR push 권한 부여
   scripts/setup-ecr-push-access.sh -u dev1

   # ③ 액세스 키 발급 — SecretAccessKey는 이때 한 번만 표시된다
   aws iam create-access-key --user-name dev1 \
     --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
   ```

   액세스 키는 메신저·메일 평문이 아니라 비밀번호 관리자 등 안전한 경로로 개발자에게 전달한다.

   **개발자 PC 설정** (앱 개발자)

   ```bash
   aws configure --profile dev1          # 받은 키, 리전 ap-northeast-2
   export AWS_PROFILE=dev1

   aws sts get-caller-identity           # Arn이 ...:user/dev1 인지 확인
   aws ecr describe-images --repository-name dev-was \
     --query 'imageDetails[].imageTags[]' --output text   # 권한 확인 (AccessDenied가 아니면 OK)

   TF_VAR_env=dev scripts/push-images.sh was
   ```

   **사용자 정리** (퇴사·권한 회수)

   ```bash
   aws iam remove-user-from-group --group-name app-developers --user-name dev1   # 권한만 회수
   # 사용자까지 지울 때: 액세스 키를 먼저 지워야 한다
   for k in $(aws iam list-access-keys --user-name dev1 --query 'AccessKeyMetadata[].AccessKeyId' --output text); do
     aws iam delete-access-key --user-name dev1 --access-key-id "$k"
   done
   aws iam delete-user --user-name dev1
   ```

   IAM 그룹에는 IAM 사용자만 넣을 수 있다. 개발자가 다른 방식으로 로그인하면 `-u` 없이 실행해 정책만 만들고 아래처럼 연결한다.

   | 개발자 로그인 방식       | 권한 주는 방법                                                                                                       |
   | ------------------------ | -------------------------------------------------------------------------------------------------------------------- |
   | IAM 사용자(액세스 키)    | `scripts/setup-ecr-push-access.sh -u <사용자>`                                                                     |
   | IAM 역할(AssumeRole)     | `aws iam attach-role-policy --role-name <역할> --policy-arn arn:aws:iam::<계정 ID>:policy/app-developers-ecr-push` |
   | IAM Identity Center(SSO) | 권한 세트(permission set)에 같은 정책 내용을 넣어 할당                                                               |

   > 실무에서는 오래 쓰는 액세스 키보다 IAM Identity Center(SSO)나 역할(임시 자격 증명)을 권장한다. 이 실습은 5.6.3과 같이 IAM 사용자로 진행한다.
   >
3. **EKS 조회 권한**(상태 확인용): 지금 코드에서는 클러스터를 만든 주체와 bastion만 클러스터에 접근할 수 있다. 개발자도 보려면 eks.tf에 개발자용 `aws_eks_access_entry`를 추가하고 `AmazonEKSViewPolicy`(읽기 전용)를 연결한다. 쓰기 권한은 주지 않는다. 클러스터 변경은 Git으로만 한다.
4. **Argo CD UI 접속**(선택): admin 계정을 공유하기보다 읽기 전용 계정을 따로 만든다.

#### 3) 변경 종류별 절차

| 변경 내용                               | 고치는 파일                                                     | 이미지 빌드 | 태그 올리기                                           |
| --------------------------------------- | --------------------------------------------------------------- | ----------- | ----------------------------------------------------- |
| NGINX 설정                              | `gitops/default.conf`                                         | ✗          | ✗ (ConfigMap 해시가 바뀌어 web 파드가 다시 만들어짐) |
| 레플리카 수, 리소스, 프로브, 환경 변수  | `gitops/<앱>.yaml`                                            | ✗          | ✗                                                    |
| was 앱 코드                             | mywas2 저장소에 커밋 → `app/was/Dockerfile`의 `APP_COMMIT` | ✓          | ✓                                                    |
| 베이스 이미지, 패키지                   | `app/<앱>/Dockerfile`                                         | ✓          | ✓                                                    |
| NodePort, 이미지 이름(`web`, `was`) | **수정 금지** (테라폼이 덮어씀)                           | -           | -                                                     |

**매니페스트만 바꾸는 경우** (예: web 파드를 3개로)

```bash
sed -i '' 's/replicas: 2 # web1, web2/replicas: 3/' gitops/web.yaml
git add gitops && git commit -m "web replicas 3" && git push
kubectl -n argocd get application -w               # OutOfSync → Synced
kubectl get pods -l app=web -o wide
```

#### 4) 앱 코드 변경 배포 (예: was 1.0.0 → 1.0.1)

```bash
cd ch05/5.6
git pull

# ① 코드 반영: 앱 저장소(mywas2)에 커밋한 뒤 그 커밋으로 바꾼다
sed -i '' 's/^ARG APP_COMMIT=.*/ARG APP_COMMIT=<새 커밋>/' app/was/Dockerfile

# ② 로컬 테스트 (PC 아키텍처 그대로 빌드)
docker build -t was:dev app/was
docker run --rm -p 5000:5000 was:dev      # DB·Redis가 없으므로 기동·import 정도만 확인

# ③ 태그 올리기 (이 값이 배포 버전이다)
sed -i '' 's/image: was:1.0.0/image: was:1.0.1/' gitops/was.yaml

# ④ ECR에 push — 반드시 git push보다 먼저
#    (GitHub Actions로 자동화했다면 이 단계는 생략한다 → "참고: GitHub Actions로 이미지 자동 빌드·push")
TF_VAR_env=dev scripts/push-images.sh was      # 빌드 → ECR dev-was:1.0.1
# 다른 환경도 운영 중이면 그 환경의 ECR에도 push (아래 "주의할 점" 참고)
# TF_VAR_env=stg  scripts/push-images.sh was
# TF_VAR_env=prod scripts/push-images.sh was

# ⑤ Git 반영 (PR → 리뷰 → main merge)
git checkout -b was-1.0.1
git add app/was gitops/was.yaml
git commit -m "was 1.0.1: <변경 내용>"
git push -u origin was-1.0.1
```

main에 merge되면 다음이 일어난다.

```txt
Argo CD (최대 120초 안에 감지) ─ OutOfSync → Sync
  └─ was Deployment 이미지가 …/dev-was:1.0.1로 바뀜 → 롤링 업데이트
     (새 파드가 /healthz Ready가 된 뒤 기존 파드 종료, AZ마다 하나씩)
```

확인:

```bash
kubectl -n argocd get application web-was          # Synced / Healthy
kubectl get pods -l app=was -w
kubectl get deploy was -o jsonpath='{.spec.template.spec.containers[0].image}'
curl -s $(terraform output -raw web_url)/healthz   # OK
```

**롤백**: Git 커밋을 되돌린다. 이전 태그의 이미지는 ECR에 남아 있다(최근 10개 보관).

```bash
git revert <커밋> && git push      # 태그가 1.0.0으로 돌아가고 Argo CD가 다시 배포
```

#### 5) GitOps 주의할 점

- **이미지를 먼저 push하고, 그다음 git push한다.** 순서가 바뀌면 새 파드가 `ImagePullBackOff`가 된다. 기존 파드는 계속 동작하므로 서비스는 멈추지 않지만 배포가 멈춘다.
- **태그는 매번 새로 쓴다.** ECR이 `IMMUTABLE`이라 같은 태그로는 push되지 않는다. 스크립트는 이 경우 건너뛰기만 하므로, 코드를 바꿨는데 배포되지 않으면 태그를 올렸는지 먼저 확인한다.
- **모든 환경이 같은 gitops/를 본다.** dev, stg, prod의 Argo CD가 모두 `main` 브랜치의 `ch05/5.6/gitops`를 읽으므로 main에 merge하는 순간 **세 환경에 동시에 배포**된다. 그래서 태그를 올리기 전에 운영 중인 모든 환경의 ECR에 push한다. `terraform apply`를 다시 해도 태그 변경을 감지해 그 환경의 ECR에 push한다. 환경별로 차례로 배포하려면 아래 "환경별 순차 배포"를 참고한다.
- **클러스터를 kubectl로 직접 고치지 않는다.** `kubectl scale deploy web --replicas=1`처럼 바꾸면 `selfHeal`이 Git 상태로 되돌린다. gitops/에서 리소스를 지우면 `prune`이 클러스터에서도 지운다.
- **먼저 push**: Application은 Git 저장소를 읽으므로 gitops/가 `gitops_repo_revision` 브랜치에 없으면 동기화가 실패한다(`kubectl -n argocd describe application web-was`로 확인).
- **이미지 이름**: gitops/의 `image: web:<태그>`, `image: was:<태그>`에서 이름 부분(web, was)은 Application이 ECR 주소로 바꾸므로 그대로 둔다. `push-images.sh`와 ecr.tf도 이 줄에서 태그를 읽는다.
- **NodePort**: gitops/의 nodePort 값은 Application이 테라폼 변수 값으로 덮어쓴다. 포트를 바꾸려면 gitops/가 아니라 `web_node_port`·`was_node_port` 변수를 바꾸고 `terraform apply` 한다.
- **비공개 저장소**: Argo CD에 저장소 자격 증명(Secret, 레이블 `argocd.argoproj.io/secret-type=repository`)을 추가로 등록해야 한다.
- **apply 완료 시점**: 테라폼은 Application 생성까지만 기다린다. web·was 파드가 Ready가 되는지는 `kubectl -n argocd get application`으로 확인한다.
- **삭제**: Application에 finalizer를 두지 않아 `terraform destroy`가 Argo CD 때문에 멈추지 않는다. Argo CD가 만든 리소스는 클러스터와 함께 삭제되고 AWS 리소스를 만들지 않으므로 남는 것이 없다. ECR 리포지토리는 `force_delete`로 이미지가 있어도 함께 지워진다.

#### 6) 환경별 순차 배포 (개선안)

dev에서 확인한 뒤 stg, prod로 넘기려면 gitops/를 kustomize overlay로 나눈다(이 실습 코드에는 아직 반영하지 않았다).

```txt
gitops/
├── base/                         # 지금의 web.yaml, was.yaml, default.conf
└── overlays/
    ├── dev/kustomization.yaml    # images: was → newTag: 1.0.1
    ├── stg/kustomization.yaml    # images: was → newTag: 1.0.0
    └── prod/kustomization.yaml   # images: was → newTag: 1.0.0
```

- 테라폼의 `gitops_repo_path`를 `ch05/5.6/gitops/overlays/${var.env}`로 바꾼다.
- 배포할 때는 dev overlay의 태그만 올리고, 확인한 뒤 stg → prod 순서로 태그를 올리는 PR을 따로 만든다.
- dev에서 검증한 이미지를 다시 빌드하지 않고 그대로 쓰는 것이 좋다. 환경마다 ECR이 따로 있으면 이미지를 복사해야 하므로, 이 방식에서는 ECR 리포지토리 하나를 모든 환경이 함께 쓰는 편이 간단하다.
- 이미지 빌드·push(④)는 GitHub Actions로 옮길 수 있다([참고: GitHub Actions로 이미지 자동 빌드·push](#참고-github-actions로-이미지-자동-빌드push)). 더 나아가 `app/**`가 바뀌면 빌드해서 ECR에 push하고 태그를 올리는 PR을 자동으로 만들면 개발자는 PR만 다루면 된다.

### 5.6.8 삭제

로드 밸런서를 포함한 모든 AWS 리소스가 State에 있으므로 한 번에 삭제된다. Argo CD·db-init이 노드 그룹보다 먼저 지워지도록 의존성을 걸어 두었다. 환경별로 State가 다르므로 **환경마다** apply할 때와 같은 `TF_VAR_env`·워크스페이스로 실행한다.

```bash
export TF_VAR_env=dev
terraform workspace select $TF_VAR_env
terraform destroy -auto-approve
```

> **비용 주의**: 환경 하나마다 EKS 컨트롤 플레인, t3.medium 노드 4대, NAT 게이트웨이 2개, ALB·NLB, RDS, ElastiCache가 시간당 과금된다. ECR은 저장 용량(GB·월)만큼 과금된다(수명 주기 정책으로 태그 이미지는 최근 10개만 보관). 세 환경을 모두 띄우면 비용도 세 배다. 실습이 끝나면 바로 삭제한다. 비용을 줄이려면 `terraform.tfvars`에 `db_multi_az = false`를 넣는다.

> **할당량 주의**: 환경마다 NAT용 탄력적 IP를 2개 쓴다. 리전 기본 할당량이 5개이므로 세 환경(6개)을 동시에 띄우려면 Service Quotas에서 할당량을 늘려야 한다.

### 참고: GitHub Actions로 이미지 자동 빌드·push

5.6.7의 ④(개발자 PC에서 `scripts/push-images.sh` 실행)를 GitHub Actions로 옮기면, 소스 코드를 GitHub에 push할 때 **이미지 빌드와 ECR push가 자동으로** 일어난다. 개발자 PC에는 Docker도, AWS 액세스 키도 필요 없다.

```txt
Developer ─git push (PR → main merge)─▶ GitHub
                                           │
            ┌──────────────────────────────┴───────────────────────────────┐
            ▼                                                              ▼
GitHub Actions (ecr-push.yml)                                   Argo CD (최대 120초 안에 감지)
  ├─ PR   : 태그를 올렸는지 확인 + 빌드만 (push 안 함)                    └─ 새 태그로 롤링 업데이트
  └─ main : OIDC로 IAM 역할 gha-ecr-push 인수                                  │ ③ Image Pull
            → scripts/push-images.sh → ECR <env>-web, <env>-was ◀──────────────┘
```

| 항목       | 내용                                                                                                                  |
| ---------- | --------------------------------------------------------------------------------------------------------------------- |
| 트리거     | `ch05/5.6/app/**`, `gitops/web.yaml`, `gitops/was.yaml`가 바뀐 push(main)·PR, 수동 실행(`workflow_dispatch`) |
| AWS 인증   | GitHub OIDC → IAM 역할 `gha-ecr-push` (액세스 키를 GitHub에 저장하지 않는다)                                       |
| 권한       | 개발자와 같은 정책 `app-developers-ecr-push` (ECR push만. 5.6.7 "처음 한 번 하는 설정" 2 참고)                      |
| 빌드·push | 기존 `scripts/push-images.sh`를 그대로 쓴다. 태그는 `gitops/<앱>.yaml`에서 읽고, 이미 있는 태그는 건너뛴다        |
| 대상 환경  | 저장소 변수 `ECR_ENVS`(예: `["dev"]`, `["dev","stg","prod"]`)의 환경마다 matrix로 push                          |

#### 1. AWS: OIDC 공급자와 IAM 역할 만들기 (인프라 담당자, 한 번)

IAM 관리 권한이 있는 자격 증명으로 실행한다. `REPO`는 이 코드가 있는 GitHub 저장소(`<owner>/<repo>`)다.

```bash
cd ch05/5.6
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REPO=<owner>/<repo>

# ① GitHub OIDC 공급자 (계정에 하나만 있으면 된다. 이미 있으면 EntityAlreadyExists → 무시)
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com

# ② 신뢰 정책: 이 저장소의 main 브랜치에서 실행된 워크플로만 역할을 쓸 수 있다
cat > /tmp/gha-trust.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Federated": "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com" },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
        "token.actions.githubusercontent.com:sub": "repo:${REPO}:ref:refs/heads/main"
      }
    }
  }]
}
EOF
aws iam create-role --role-name gha-ecr-push \
  --assume-role-policy-document file:///tmp/gha-trust.json \
  --tags Key=Role,Value=ci-ecr-push

# ③ 권한: 개발자용 ECR push 정책을 역할에 연결 (정책이 없으면 먼저 만든다)
scripts/setup-ecr-push-access.sh
aws iam attach-role-policy --role-name gha-ecr-push \
  --policy-arn arn:aws:iam::${ACCOUNT_ID}:policy/app-developers-ecr-push

aws iam get-role --role-name gha-ecr-push --query Role.Arn --output text   # ④에서 쓴다
```

- 신뢰 정책의 `sub`를 `ref:refs/heads/main`으로 묶었으므로 **PR이나 다른 브랜치의 워크플로는 역할을 인수할 수 없다.** 리뷰를 거쳐 main에 들어온 코드만 ECR에 올라간다.
- 잡에 `environment:`를 지정하면 `sub`가 `repo:<owner>/<repo>:environment:<이름>`으로 바뀐다. 그때는 신뢰 정책도 그 값으로 바꾼다.
- 이 역할은 ECR push만 할 수 있다. 테라폼 파이프라인용 역할(아래 "참고: GitOps로 적용하기")과 따로 둔다.

#### 2. GitHub: 저장소 변수 등록

Settings → Secrets and variables → Actions → **Variables**에 넣는다(ARN은 비밀 값이 아니므로 Secrets가 아니어도 된다). gh CLI로도 할 수 있다.

```bash
gh variable set ECR_PUSH_ROLE_ARN --body "arn:aws:iam::${ACCOUNT_ID}:role/gha-ecr-push"
gh variable set ECR_ENVS --body '["dev"]'     # stg·prod도 운영 중이면 '["dev","stg","prod"]'
```

`ECR_ENVS`에는 **`terraform apply`로 ECR 리포지토리가 만들어진 환경만** 넣는다. 없는 환경을 넣으면 그 환경의 push가 `repository ... does not exist`로 실패한다. 환경을 destroy하면 목록에서도 뺀다.

#### 3. 워크플로 파일

워크플로는 **저장소 루트**의 `.github/workflows/`에 있어야 실행된다(`ch05/5.6/.github/` 아래는 GitHub가 읽지 않는다).

```yaml
# .github/workflows/ecr-push.yml
name: ecr-push

on:
  push:
    branches: [main]
    paths:
      - "ch05/5.6/app/**"
      - "ch05/5.6/gitops/web.yaml"
      - "ch05/5.6/gitops/was.yaml"
  pull_request:
    paths:
      - "ch05/5.6/app/**"
      - "ch05/5.6/gitops/web.yaml"
      - "ch05/5.6/gitops/was.yaml"
  workflow_dispatch:      # 수동 실행 (main에서만 역할 인수 가능)

permissions:
  contents: read

jobs:
  # ---------- PR: 앱을 바꿨는데 태그를 안 올렸으면 실패, 이미지는 빌드만 해 본다 ----------
  check:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: ch05/5.6
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0   # base 브랜치와 비교하려고 전체 이력을 받는다

      - name: 태그를 올렸는지 확인
        run: |
          base="origin/${{ github.base_ref }}"
          tag_of() { sed -nE "s/^[[:space:]]*image:[[:space:]]*$1:([^[:space:]#]+).*/\1/p" | head -1; }
          for app in web was; do
            git diff --quiet "$base"...HEAD -- "app/$app" && continue   # 이 앱은 바뀌지 않음
            old=$(git show "$base:ch05/5.6/gitops/$app.yaml" | tag_of "$app")
            new=$(tag_of "$app" < "gitops/$app.yaml")
            if [ "$old" = "$new" ]; then
              echo "::error file=ch05/5.6/gitops/$app.yaml::app/$app 이 바뀌었는데 태그($new)가 그대로입니다. gitops/$app.yaml의 태그를 올리세요."
              exit 1
            fi
            echo "[$app] $old → $new"
          done

      - uses: docker/setup-buildx-action@v3

      - name: 빌드 확인 (push 안 함)
        run: |
          for app in web was; do
            docker buildx build --platform linux/amd64 --provenance=false "app/$app"
          done

  # ---------- main: 빌드해서 ECR에 push ----------
  push:
    if: github.event_name != 'pull_request'
    runs-on: ubuntu-latest
    permissions:
      id-token: write    # OIDC 토큰 발급
      contents: read
    strategy:
      fail-fast: false
      matrix:
        env: ${{ fromJSON(vars.ECR_ENVS || '["dev"]') }}
    concurrency:
      group: ecr-push-${{ matrix.env }}   # 같은 환경에 동시에 push하지 않는다
      cancel-in-progress: false
    defaults:
      run:
        working-directory: ch05/5.6
    steps:
      - uses: actions/checkout@v4

      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ vars.ECR_PUSH_ROLE_ARN }}
          aws-region: ap-northeast-2

      - uses: docker/setup-buildx-action@v3

      - name: 빌드·push → ECR ${{ matrix.env }}-web, ${{ matrix.env }}-was
        env:
          TF_VAR_env: ${{ matrix.env }}
        run: scripts/push-images.sh
```

- GitHub 호스팅 러너(`ubuntu-latest`)는 x86_64이므로 linux/amd64 빌드가 에뮬레이션 없이 빠르다.
- `push-images.sh`는 ECR에 이미 있는 태그를 건너뛰므로, 태그를 바꾸지 않은 앱은 빌드하지 않는다. 그래서 web·was를 구분하지 않고 항상 둘 다 넘겨도 된다.
- ECR은 리전 공개 엔드포인트라서, 테라폼 파이프라인과 달리 `admin_cidr`나 셀프 호스팅 러너가 필요 없다.

#### 4. 바뀐 개발 절차

5.6.7 "앱 코드 변경 배포"에서 ④(ECR push)가 빠지고 PR만 다룬다.

```bash
cd ch05/5.6
git checkout -b was-1.0.1

sed -i '' 's/^ARG APP_COMMIT=.*/ARG APP_COMMIT=<새 커밋>/' app/was/Dockerfile   # ① 코드 반영
sed -i '' 's/image: was:1.0.0/image: was:1.0.1/' gitops/was.yaml                # ③ 태그 올리기

git add app/was gitops/was.yaml
git commit -m "was 1.0.1: <변경 내용>"
git push -u origin was-1.0.1     # PR 생성 → check 잡(태그 확인·빌드) 통과 → 리뷰 → main merge
```

merge 후 확인:

```bash
gh run watch                                                     # ecr-push 워크플로 진행 상황
aws ecr describe-images --repository-name dev-was \
  --query 'imageDetails[].imageTags[]' --output text              # 1.0.1이 있으면 push 완료
kubectl -n argocd get application web-was                         # Synced / Healthy
```

#### 주의할 점

- **merge 직후 잠깐 `ImagePullBackOff`가 날 수 있다.** main merge 한 번으로 워크플로(빌드·push 1~3분)와 Argo CD(최대 120초 안에 감지)가 동시에 움직이므로, 이미지가 올라가기 전에 새 파드가 만들어질 수 있다. kubelet이 이미지 pull을 계속 재시도하므로(간격 최대 5분) push가 끝나면 스스로 회복되고, 그동안 기존 파드가 계속 응답한다(롤링 업데이트). 이것도 피하려면 5.6.7 "환경별 순차 배포"의 마지막 항목처럼 "이미지 빌드·push → 태그를 올리는 PR 자동 생성" 순서로 바꾼다.
- **was 앱 코드 저장소(mywas2)에 커밋해도 이 워크플로는 돌지 않는다.** 이 저장소의 `app/was/Dockerfile`의 `APP_COMMIT`과 태그를 바꾸는 PR을 만들어야 한다.
- **태그 규칙은 그대로다.** ECR이 `IMMUTABLE`이라 같은 태그로는 덮어쓸 수 없다. PR의 check 잡이 "앱을 바꿨는데 태그가 그대로"인 경우를 막아 준다.
- **`terraform apply`와 동시에 돌면** 둘 다 같은 태그를 push하려다 한쪽이 `ImageTagAlreadyExistsException`으로 실패할 수 있다. 이미지는 이미 올라간 상태이므로 실패한 워크플로를 다시 실행하면(건너뜀) 된다.
- **개발자 PC의 ECR push 권한**은 워크플로가 안정되면 회수해도 된다(`aws iam remove-user-from-group --group-name app-developers --user-name dev1`). 그러면 ECR의 이미지는 모두 main에 merge된 코드로만 만들어진다.
- **정리**: 역할·OIDC 공급자를 지울 때는 정책 연결부터 끊는다.

  ```bash
  aws iam detach-role-policy --role-name gha-ecr-push \
    --policy-arn arn:aws:iam::${ACCOUNT_ID}:policy/app-developers-ecr-push
  aws iam delete-role --role-name gha-ecr-push
  # 다른 워크플로가 쓰지 않으면
  aws iam delete-open-id-connect-provider \
    --open-id-connect-provider-arn arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com
  ```

### 참고: GitOps로 적용하기

GitOps는 **Git 저장소를 기준으로 삼아 사람이 PC에서 `terraform apply`를 실행하지 않고 PR과 merge로 변경을 반영하는 방식**이다. 이 실습처럼 인프라와 앱이 섞인 코드라면 **인프라는 테라폼 파이프라인으로, 앱은 Argo CD로 나누는 구성**이 일반적이다.

#### 방법 비교

| 방법                                       | 동작                                                                       | 적합한 경우                                    |
| ------------------------------------------ | -------------------------------------------------------------------------- | ---------------------------------------------- |
| **GitHub Actions / GitLab CI**       | PR이 열리면 `plan` 결과를 PR 코멘트로 남기고, main에 merge되면 `apply` | 가장 일반적이고 따로 운영할 서버가 없다 (권장) |
| **Atlantis**                         | PR 코멘트에 `atlantis plan`, `atlantis apply`를 쓰면 실행              | 여러 팀이 PR 안에서 리뷰하고 바로 적용할 때    |
| **HCP Terraform (VCS 연동)**         | 저장소를 연결하면 plan/apply, State, 잠금을 SaaS가 관리                    | 관리형 서비스를 쓰고 싶을 때                   |
| **Flux tofu-controller, Crossplane** | 클러스터 안의 컨트롤러가 Git을 계속 감시하고 맞춤                          | 쿠버네티스 중심 조직. 이 실습에는 과하다       |

엄밀한 GitOps(pull 방식으로 계속 맞추는 방식)는 Argo CD·Flux가 쿠버네티스 매니페스트에 하는 방식이다. 테라폼은 보통 CI 파이프라인으로 push 방식의 GitOps를 구현한다.

#### 권장 구조

```txt
Git 저장소
├── infra/            ← 테라폼 (VPC, EKS, ECR, RDS, ElastiCache, LB, Route 53)
│     └─ GitHub Actions: PR → plan, merge → apply
└── apps/             ← 쿠버네티스 매니페스트 (was, web, db-init)
      └─ Argo CD가 클러스터에서 Git을 감시해 자동으로 동기화
```

이 실습은 이미 앱(apps/ 역할)을 gitops/로 분리해 Argo CD에 맡겼다. 그래서 앱 이미지나 설정을 바꿀 때 테라폼을 다시 실행하지 않아도 된다.

다만 테라폼은 여전히 helm·kubernetes 프로바이더로 클러스터에 접속해 Argo CD와 db-init을 만든다. 퍼블릭 엔드포인트를 `admin_cidr`(실습 PC의 IP)로만 열어 두었으므로, IP가 매번 바뀌는 GitHub 호스팅 러너에서 실행하려면 셀프 호스팅 러너(VPC 안)를 쓰거나 Argo CD 설치를 별도 단계로 분리해야 한다.

#### 테라폼 파이프라인 구성 단계

**1. State를 원격 백엔드로**

지금 State는 실습 PC의 로컬 파일이라 CI가 읽을 수 없다. S3 버킷을 하나 만들고 versions.tf에 백엔드를 추가한 뒤 `terraform init -migrate-state`로 로컬 State를 옮긴다. 환경마다 `key`를 다르게 하거나 워크스페이스를 그대로 쓰면 된다(S3 백엔드는 `env:/<워크스페이스>/` 경로에 저장).

```hcl
terraform {
  backend "s3" {
    bucket       = "<state 버킷>"
    key          = "ch05/5.6/terraform.tfstate"
    region       = "ap-northeast-2"
    encrypt      = true
    use_lockfile = true   # S3 잠금 파일로 동시 apply 방지 (Terraform 1.10+)
  }
}
```

**2. AWS 인증은 OIDC로**

액세스 키를 GitHub에 저장하지 않는다. GitHub OIDC 공급자와 CI용 IAM 역할을 만들고, 역할의 신뢰 정책에서 `token.actions.githubusercontent.com`을 허용한다. 이때 `sub` 조건으로 저장소와 GitHub environment(`repo:<owner>/<repo>:environment:prod` 등)를 제한하면 환경별로 다른 역할을 쓰게 할 수 있다.

**3. 비밀 값은 GitHub Secrets로**

`terraform.tfvars`는 커밋하지 않는다. `db_password`는 Secrets에 넣고 `TF_VAR_db_password` 환경 변수로 넘긴다.

**4. 워크플로 예시**

```yaml
# .github/workflows/terraform.yml
name: terraform
on:
  pull_request:
    paths: ["ch05/5.6/**"]
  push:
    branches: [main]
    paths: ["ch05/5.6/**"]

permissions:
  id-token: write        # OIDC
  contents: read
  pull-requests: write   # plan 결과 코멘트

jobs:
  terraform:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: ch05/5.6
    environment: dev       # GitHub environment별로 AWS_ROLE_ARN(CI용 역할), 승인자를 다르게 둔다
    env:
      TF_VAR_env: dev
      TF_VAR_db_password: ${{ secrets.DB_PASSWORD }}
      TF_VAR_admin_cidr: ${{ vars.ADMIN_CIDR }}
    steps:
      - uses: actions/checkout@v4
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ vars.AWS_ROLE_ARN }}
          aws-region: ap-northeast-2
      - uses: hashicorp/setup-terraform@v3

      - run: terraform fmt -check -recursive
      - run: terraform init -input=false
      - run: terraform workspace select -or-create $TF_VAR_env
      - run: terraform validate
      - run: terraform plan -input=false -no-color -out=tfplan

      - if: github.event_name == 'push'
        run: terraform apply -input=false tfplan
```

**5. 보호 장치**

- main 브랜치 보호: PR 리뷰를 필수로 하고 plan이 성공해야 merge할 수 있게 한다.
- 환경별로 GitHub environment(`dev`, `stg`, `prod`)를 두고, `prod`에는 승인자를 지정한다. 승인을 받아야 prod apply가 실행된다. dev → stg → prod 순서로 잡을 나누거나 matrix로 돌린다.
- destroy는 파이프라인에 넣지 않는다. 따로 수동 워크플로(`workflow_dispatch`)로 둔다.

#### 이 실습 코드에서 주의할 점

- **EKS 접근 권한**: `bootstrap_cluster_creator_admin_permissions = true`이므로 클러스터를 만든 IAM 주체만 관리자가 된다. PC에서 만든 클러스터를 CI 역할로 이어서 관리하려면 eks.tf에 CI 역할용 `aws_eks_access_entry`를 추가해야 한다.
- **State 소유**: State를 S3로 옮긴 뒤에는 PC에서 만든 환경을 CI가 그대로 이어받는다. 같은 환경을 PC와 CI에서 동시에 실행해도 `use_lockfile` 잠금이 막아 준다.
- **Git 저장소**: 작업 폴더가 Git 저장소가 아니라면 `git init`과 GitHub 원격 저장소 연결부터 한다.
