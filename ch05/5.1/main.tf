# random 프로바이더로 임의의 비밀번호를 생성한다.
# 생성된 값은 State 파일에 평문으로 저장된다. (5장 State 실습 포인트)
resource "random_password" "password" {
  length           = 16                       # 비밀번호 길이 (16자)
  special          = true                     # 특수문자 포함 여부
  override_special = "!#$%&*()-_=+[]{}<>?/"   # 사용할 특수문자 집합을 직접 지정
}

# 생성된 비밀번호를 출력값으로 노출한다.
output "password" {
  value     = random_password.password.result
  sensitive = true # plan/apply 출력에서 값을 (sensitive)로 가린다. 단, State 파일에는 평문으로 남는다.
                   # 실제 값 확인: terraform output -raw password
}
