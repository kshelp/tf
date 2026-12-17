# 5.8 Prometheus와 Grafana를 통한 모니터링

5.6의 EKS 기반 3계층(Web-WAS-DB) 구성에 Prometheus와 Grafana를 더하고, 앱 배포를 별도 저장소 [tf-apps](https://github.com/kshelp/tf-apps)로 분리한 구성이다.

5.6과 다른 점은 두 가지다.

- **모니터링**: `kube-prometheus-stack` Helm 차트로 Prometheus와 Grafana를 설치하고, web(NGINX) 메트릭을 수집한다.
- **앱 배포 분리**: 테라폼은 앱 이미지를 빌드하지 않는다. 이미지 소스와 매니페스트는 tf-apps에서만 관리한다. 그래서 `terraform apply`에 Docker가 필요 없다.

## 5.8.1 구성

### 1) 역할 분담

| 담당           | 하는 일                                                                                             | 위치                                                         |
| -------------- | --------------------------------------------------------------------------------------------------- | ------------------------------------------------------------ |
| 테라폼         | VPC, EKS, RDS, ElastiCache, 로드 밸런서, 빈 ECR 리포지토리, Argo CD, Prometheus·Grafana, DB 초기화 | 이 폴더                                                      |
| GitHub Actions | web·was 이미지 빌드, ECR push                                                                      | tf-apps의 `app/`, `.github/workflows/docker-publish.yml` |
| Argo CD        | web·was 배포, 메트릭 수집 대상(PodMonitor) 등록                                                    | tf-apps의 `gitops/`                                        |

### 2) 배포 흐름

```txt
개발자 ─ git push ─▶ tf-apps 저장소
                      ├─ GitHub Actions ─ 이미지 빌드·push ─▶ ECR (dev-web, dev-was)
                      └─ gitops/ ◀─ 2분마다 확인 ─ Argo CD ─ 동기화 ─▶ EKS의 web·was 파드
                                                                        (이미지는 ECR에서 pull)
```

### 3) 모니터링 흐름

```txt
NGINX 127.0.0.1:8081/stub_status ◀─ exporter 사이드카 :9113 ◀─┐
node-exporter (모든 노드: CPU·메모리·디스크)               ◀─┼─ Prometheus ◀─ Grafana
kube-state-metrics (Deployment·파드 상태)                   ◀─┤
kubelet (컨테이너 CPU·메모리)                               ◀─┘
```

Argo CD가 was 노드를 쓰므로 Prometheus, Grafana, Operator, kube-state-metrics는 web 노드에 둔다. 모든 노드에 EKS 클러스터 보안 그룹이 붙어 있어 수집용 보안 그룹 규칙은 추가하지 않는다.

### 4) 5.6에서 바뀐 파일

| 파일                     | 내용----                                                      |
| ------------------------ | ------------------------------------------------------------- |
|                          |                                                               |
| dashboards/              | Grafana 추가 대시보드 JSON (monitoring.tf가 등록)             |
| outputs.tf               | Grafana·Prometheus 접속 명령, 이미지 워크플로 실행 명령 추가 |
| scripts/check-prereqs.sh | Docker 점검 제거                                              |
| tf-apps-monitoring.patch | tf-apps에 적용할 NGINX 메트릭 설정                            |

5.6에 있던 `app/`, `gitops/`, `scripts/push-images.sh`, `scripts/setup-ecr-push-access.sh`는 이 폴더에 없다.

## 5.8.2 사전 준비

- 도구: terraform 1.10 이상, AWS CLI, git, kubectl, GitHub CLI(`gh auth login`으로 로그인)
- AWS: 관리자 권한 자격 증명, 서울 리전의 키 페어 `mykey`
- tf-apps 저장소: `tf`와 같은 상위 폴더에 clone
- GitHub Actions용 IAM 역할과 tf-apps의 Actions 설정(아래 표). 역할은 이 폴더의 `github_actions.tf`가 만든다(`terraform.tfvars`에 `github_create_oidc_provider` 필수, 계정에 GitHub OIDC 공급자가 이미 있으면 `false`). apply 후 `terraform output -raw github_actions_secret_command`로 Secret 등록 명령을 확인한다. 나머지는 [tf-apps README](https://github.com/kshelp/tf-apps#사전-설정)의 "사전 설정"을 따른다.

| 종류     | 이름                | 값                                          |
| -------- | ------------------- | ------------------------------------------- |
| Secret   | `AWS_ROLE_ARN`    | ECR push 권한이 있는 IAM 역할 ARN           |
| Variable | `ECR_REPO_PREFIX` | `dev-`                                    |
| Variable | `AWS_REGION`      | `ap-northeast-2` (기본값이므로 생략 가능) |

> **주의**: 5.6과 5.8은 리소스 이름이 같다(`dev-myeks` 등). 같은 계정에 동시에 올리지 말고, 5.6을 먼저 삭제한다.

## 5.8.3 실행

### 1. tf-apps에 모니터링 설정 반영 (처음 한 번)

tf-apps에 `gitops/web-monitor.yaml`이 이미 있으면 건너뛴다.

```bash
cd tf-apps
git apply ../tf/ch05/5.8/tf-apps-monitoring.patch
git add gitops
git commit -m "Add NGINX metrics for Prometheus"
git push
```

이 push로 이미지 워크플로도 실행된다. ECR 리포지토리가 아직 없으면 실패하지만, 3단계에서 다시 실행하므로 괜찮다.

### 2. 인프라 생성

```bash
cd ../tf/ch05/5.8
cp -n terraform.tfvars.example terraform.tfvars    # admin_cidr, db_password 수정
scripts/check-prereqs.sh                           # 사전 준비 점검

terraform init
terraform workspace select -or-create dev
terraform plan
terraform apply
```

### 3. 앱 이미지 올리기 (ECR을 새로 만들 때마다 한 번)

새로 만든 ECR 리포지토리는 비어 있으므로 tf-apps의 워크플로를 수동으로 실행한다.

```bash
eval "$(terraform output -raw app_image_publish_command)"
gh run list --repo kshelp/tf-apps --limit 1        # 실행 결과 확인
```

이미지가 올라가기 전까지 web·was 파드는 `ImagePullBackOff` 상태다. 워크플로가 성공하면 몇 분 안에 자동으로 정상화된다.

### 4. 배포 확인

```bash
eval "$(terraform output -raw kubeconfig_command)" # kubectl 설정

kubectl -n argocd get application web-was          # Synced, Healthy
kubectl get pods                                   # web·was 파드 Running (web은 2/2)
kubectl -n monitoring get pods
terraform output -raw web_url                      # 브라우저로 접속할 주소
```

### 5. Argo CD UI 접속

Argo CD도 외부에 공개하지 않고 port-forward로 접속한다. 4단계에서 kubectl을 설정한 뒤, 이 폴더(`ch05/5.8`)에서 실행한다.

```bash
eval "$(terraform output -raw argocd_admin_password_command)"   # admin 암호 출력
eval "$(terraform output -raw argocd_port_forward_command)"     # 접속하는 동안 켜 둔다. 끝낼 때는 Ctrl+C
```

브라우저에서 https://localhost:8080 을 열고 사용자 `admin`과 출력된 암호로 로그인한다. `http`가 아니라 `https`다. 자체 서명 인증서라 경고가 나오면 고급 → 계속 진행을 누른다.

| 할 일                | 방법                                                                                     |
| -------------------- | ---------------------------------------------------------------------------------------- |
| 배포 상태 확인       | `web-was` 애플리케이션이 `Synced`(Git과 일치), `Healthy`(파드 정상)인지 본다       |
| 리소스와 로그 확인   | `web-was`를 열어 Deployment, 파드 등의 관계를 보고, 파드를 눌러 Logs와 Events를 확인한다 |
| Git 변경 바로 반영   | Refresh를 누른다. 누르지 않아도 약 2분마다 Git을 확인해 자동으로 동기화한다              |
| 배포 이력 확인       | History and Rollback에서 배포된 커밋을 본다                                              |

자동 동기화가 켜져 있어 UI에서 리소스를 직접 고쳐도 Git 상태로 되돌아가고, UI의 롤백도 쓸 수 없다. 변경하거나 되돌릴 때는 tf-apps에 push한다(5.8.5).

## 5.8.4 모니터링 사용

Prometheus는 메트릭을 수집·저장하고, Grafana는 그 데이터를 대시보드로 보여 준다. 평소에는 Grafana를 보고, 수집이 되는지 확인하거나 쿼리를 시험할 때 Prometheus를 쓴다.

### 1) UI 접속

두 UI는 외부에 공개하지 않고 port-forward로 접속한다. 5.8.3의 4단계에서 kubectl을 설정한 뒤, 이 폴더(`ch05/5.8`)에서 실행한다.

| UI         | 주소                  | 로그인                                   |
| ---------- | --------------------- | ---------------------------------------- |
| Grafana    | http://localhost:3000 | 사용자 `admin`, 암호는 아래 명령으로 확인 |
| Prometheus | http://localhost:9090 | 없음                                     |

port-forward는 실행하는 동안 터미널을 차지하므로 각각 다른 터미널에서 실행한다. 끝낼 때는 `Ctrl+C`를 누른다.

```bash
# 터미널 1: Grafana
eval "$(terraform output -raw grafana_admin_password_command)"   # admin 암호 출력
eval "$(terraform output -raw grafana_port_forward_command)"
```

```bash
# 터미널 2: Prometheus
eval "$(terraform output -raw prometheus_port_forward_command)"
```

### 2) Prometheus 활용

| 할 일               | 방법                                                                                                  |
| ------------------- | ----------------------------------------------------------------------------------------------------- |
| 수집 상태 확인      | http://localhost:9090/targets 에서 대상이 `UP`인지 본다. `DOWN`이면 함께 표시되는 오류를 확인한다 |
| 쿼리 시험           | Query 화면에 PromQL을 입력하고 Execute를 누른다. Table은 현재 값, Graph는 시간에 따른 변화를 보여 준다 |
| 경고 규칙 상태 확인 | Alerts 화면에서 차트가 기본으로 등록한 규칙을 본다. `Watchdog`은 동작 확인용이라 항상 발생 상태다     |
| 한국 시간으로 표시  | 기본은 UTC다. 오른쪽 위 설정(톱니바퀴) 아이콘에서 Use local time을 켜면 PC의 시간대로 표시된다 |

web의 NGINX 메트릭은 targets 화면의 `podMonitor/default/web/0`에서 수집한다. web 파드마다 하나씩 `UP`이면 정상이다.

### 3) Grafana 활용

**기본 대시보드**: 왼쪽 메뉴의 Dashboards에 쿠버네티스 대시보드가 미리 등록되어 있다. 오른쪽 위에서 조회 기간과 새로고침 간격을 바꾼다.

| 볼 것                      | 대시보드                                                                          |
| -------------------------- | --------------------------------------------------------------------------------- |
| 클러스터 전체 CPU·메모리   | Kubernetes / Compute Resources / Cluster                                          |
| web·was 파드별 CPU·메모리  | Kubernetes / Compute Resources / Namespace (Pods), `namespace`는 `default` 선택 |
| 파드 하나의 상세 정보      | Kubernetes / Compute Resources / Pod                                              |
| 노드 CPU·메모리·디스크     | Node Exporter / Nodes                                                             |

**추가 대시보드**: Dashboards의 Grafana.com 폴더에 "Kubernetes cluster monitoring (via Prometheus)"가 등록된다. grafana.com의 [162번 대시보드](https://grafana.com/grafana/dashboards/162-kubernetes-pod-monitoring/)를 바탕으로, 예전 메트릭 이름을 지금 이름(`node_memory_MemTotal_bytes`, `node_cpu_seconds_total`, 레이블 `namespace`·`pod` 등)으로 고치고 클러스터 메모리·CPU·파일시스템 사용률을 게이지로 바꾼 것이다. JSON은 `dashboards/kubernetes-cluster-monitoring.json`에 있고 monitoring.tf가 불러온다. 같은 방식으로 JSON 파일을 더하고 monitoring.tf의 `dashboards`에 등록하면 파드가 교체되어도 대시보드가 남는다.

**쿼리 조회**: 왼쪽 메뉴의 Explore에서 데이터 소스로 Prometheus를 고르고, 편집기를 Code로 바꾼 뒤 아래 4)의 쿼리를 실행한다.

**대시보드 만들기**: Dashboards → New → New dashboard에서 패널을 추가하고, Prometheus 데이터 소스와 쿼리를 지정해 저장한다. Grafana에 영구 저장소가 없어 파드가 교체되면 직접 만든 대시보드가 사라지므로, 보관할 것은 JSON으로 내보낸다.

**기본 대시보드 이름 바꾸기**: 기본 대시보드는 Helm 차트가 등록한 것이라 원본의 이름은 UI에서 바꿀 수 없다. 대신 원하는 이름으로 복사본을 만든다.

1. 대시보드를 열고 오른쪽 위 Edit를 누른다.
2. Save 버튼 옆의 화살표를 눌러 Save as copy를 고른다.
3. 새 이름을 입력하고 저장한다.

| 원본                                               | 복사본 이름 예시           |
| -------------------------------------------------- | -------------------------- |
| Kubernetes / Compute Resources / Cluster           | 클러스터 전체 CPU, 메모리  |
| Kubernetes / Compute Resources / Namespace (Pods)  | 파드별 CPU, 메모리         |
| Kubernetes / Compute Resources / Pod               | 파드 상세                  |
| Node Exporter / Nodes                              | 노드 CPU, 메모리, 디스크   |

원본은 그대로 남고 복사본이 목록에 추가된다. 복사본도 직접 만든 대시보드와 같아서 Grafana 파드가 교체되면 사라진다. 보관하려면 JSON으로 내보내고, 사라진 뒤에는 Dashboards → New → Import에서 다시 불러온다.

**테마 바꾸기**: 오른쪽 위 프로필 아이콘 → Profile → Preferences의 Interface theme에서 Dark(기본값), Light, System preference 중 하나를 고르고 Save를 누른다. 모든 사용자의 기본 테마는 Administration → General → Default preferences에서 바꾼다.

UI에서 바꾼 테마도 Grafana 파드가 교체되면 초기화된다. 계속 유지하려면 monitoring.tf의 `grafana` 값을 다음과 같이 바꾸고 `terraform apply`를 실행한다. 이때 파드가 다시 만들어지므로 직접 만든 대시보드는 먼저 JSON으로 내보내고, 적용 후 port-forward를 다시 실행한다.

```hcl
grafana = {
  nodeSelector              = local.monitoring_node_selector
  defaultDashboardsTimezone = "Asia/Seoul"
  "grafana.ini" = {
    users = { default_theme = "light" } # dark, light, system
  }
}
```

**시간대 바꾸기**: 기본 대시보드는 한국 시간으로 표시된다. 차트 기본값은 UTC지만 monitoring.tf에서 `defaultDashboardsTimezone = "Asia/Seoul"`로 지정했다. 다른 시간대를 쓰려면 이 값을 바꾸고 `terraform apply`를 실행한다. `browser`로 두면 접속한 PC의 시간대를 따른다.

- 지금 보는 화면만 바꾸려면 오른쪽 위 시간 범위 → Change time settings에서 시간대를 고른다.
- Explore와 직접 만든 대시보드는 기본적으로 PC의 시간대를 따르며, Profile → Preferences의 Timezone에서 바꾼다. 기본 대시보드에는 시간대가 직접 지정되어 있어 이 설정이 적용되지 않는다.

### 4) 자주 쓰는 쿼리

Prometheus와 Grafana의 Explore에서 똑같이 쓸 수 있다.

| PromQL | 의미 |
| ------ | ---- |
| `nginx_up` | NGINX 상태 수집 성공 여부. web 파드마다 1이면 정상 |
| `sum(rate(nginx_http_requests_total[5m]))` | 전체 web 파드의 초당 요청 수 |
| `nginx_connections_active` | 파드별 현재 연결 수 |
| `sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="default", container!=""}[5m]))` | web·was 파드별 CPU 사용량(코어) |
| `sum by (pod) (container_memory_working_set_bytes{namespace="default", container!=""})` | web·was 파드별 메모리 사용량(바이트) |
| `kube_deployment_status_replicas_available{namespace="default"}` | web·was의 사용 가능한 파드 수 |
| `kube_pod_container_status_restarts_total{namespace="default"}` | 컨테이너 재시작 횟수 |

was(Flask), RDS, Redis의 자체 메트릭은 수집하지 않는다. was 파드의 CPU·메모리는 위 쿼리로 보고, RDS와 Redis는 CloudWatch에서 확인한다.

### 5) 실습: 요청을 보내고 그래프 확인

1. Grafana의 Explore에서 `sum(rate(nginx_http_requests_total[5m]))`을 실행한다.
2. 새 터미널에서 요청 500개를 보낸다.

   ```bash
   URL=$(terraform output -raw web_url)
   for i in $(seq 1 500); do curl -s -o /dev/null "$URL"; done
   ```

3. 1분쯤 뒤 쿼리를 다시 실행해 값이 올라갔는지 확인한다. 수집 간격이 30초라 바로 반영되지는 않는다.

ALB 상태 검사도 요청으로 집계되므로, 요청을 보내지 않아도 값이 0은 아니다.

## 5.8.5 앱 변경

앱은 tf-apps에서만 변경한다. `terraform apply`는 필요 없다.

| 바꿀 것    | tf-apps에서 할 일                                                            |
| ---------- | ---------------------------------------------------------------------------- |
| 앱 이미지  | `app/<앱>/`을 수정하고 `gitops/<앱>.yaml`의 이미지 태그를 올려 함께 push |
| NGINX 설정 | `gitops/default.conf`를 수정해 push                                        |
| 파드 수    | `gitops/<앱>.yaml`의 `replicas`를 수정해 push                            |

태그를 올리지 않고 `app/`만 바꾸면 같은 태그가 이미 ECR에 있으므로 이미지를 새로 만들지 않는다. `kubectl`로 직접 고친 내용은 Argo CD가 Git 상태로 되돌린다.

## 5.8.6 주의할 점

- **메트릭 보존**: Prometheus는 `emptyDir`에 최대 2일(4GB)까지 저장하며, 파드가 교체되면 데이터가 사라진다. 보존하려면 EBS CSI 드라이버와 IAM 역할을 추가하고 영구 볼륨을 쓴다. 보관 기간은 `prometheus_retention`으로 바꾼다.
- **알림**: Alertmanager는 꺼져 있다. 알림이 필요하면 monitoring.tf에서 켠다.
- **노드 용량**: t3.medium은 노드당 파드가 17개까지다. exporter나 Alertmanager를 더 추가하면 모니터링 전용 노드 그룹을 고려한다.
- **환경**: tf-apps의 워크플로는 dev 리포지토리에만 이미지를 올린다. stg·prod를 쓰려면 워크플로와 IAM 역할에 해당 환경을 추가한다. 테라폼은 워크스페이스를 바꾸는 것과 별개로 `TF_VAR_env`도 같은 환경으로 지정해야 한다.
- **다른 클러스터**: Prometheus가 없는 클러스터의 Argo CD가 tf-apps를 함께 보고 있으면, PodMonitor CRD가 없어 동기화에 실패한다.
- **비공개 저장소**: tf-apps를 비공개로 바꾸면 Argo CD에 저장소 자격 증명을 등록해야 한다(Argo CD UI의 Settings → Repositories).
- **State와 암호**: DB 암호와 IAM 사용자의 초기 암호가 State에 평문으로 남는다. `terraform.tfstate*`와 `terraform.tfvars`를 Git에 올리지 않는다. 배포 사용자의 액세스 키는 테라폼이 아니라 IAM 콘솔이나 AWS CLI로 발급한다.

## 5.8.7 문제 해결

| 증상                                 | 확인할 것                                                                |
| ------------------------------------ | ------------------------------------------------------------------------ |
| web·was 파드가 `ImagePullBackOff` | 3단계의 워크플로가 성공했는지, `ECR_REPO_PREFIX`가 `dev-`인지 확인   |
| 워크플로가 ECR 단계에서 실패         | ECR 리포지토리가 있는지(2단계), `AWS_ROLE_ARN`의 역할이 있는지 확인    |
| `nginx_up`이 조회되지 않음         | `kubectl get podmonitor web`으로 확인. 없으면 1단계가 push되지 않은 것 |
| `nginx_up`이 0                     | `kubectl logs deploy/web -c exporter`로 오류 확인                      |
| port-forward에서 `address already in use` | 이미 쓰는 포트다. `kubectl -n monitoring port-forward svc/monitoring-grafana 3001:80`처럼 앞의 번호를 바꾼다 |
| Argo CD UI가 열리지 않음 | 주소가 `https://`로 시작하는지, port-forward가 실행 중인지 확인 |
| Grafana에 데이터가 없음 | 조회 기간을 최근으로 바꾸고, Prometheus의 targets 화면에서 대상이 `UP`인지 확인 |
| port-forward나 kubectl 연결 실패     | 현재 공인 IP가 `admin_cidr`에 포함되는지 확인                          |

## 5.8.8 삭제

```bash
terraform workspace show    # dev인지 확인
terraform destroy
```

RDS는 최종 스냅샷 없이 삭제되므로 DB 데이터를 복구할 수 없다. ECR 리포지토리와 그 안의 이미지도 함께 삭제된다. 다시 만들 때는 2단계부터 진행하고, 3단계의 이미지 올리기도 다시 실행한다.
