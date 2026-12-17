# =============================================================================
# monitoring.tf — Prometheus·Grafana 설치 (helm 프로바이더, versions.tf)
# -----------------------------------------------------------------------------
# kube-prometheus-stack 차트 하나로 다음을 설치한다.
#   Prometheus Operator : ServiceMonitor·PodMonitor(CRD)를 읽어 Prometheus 수집 설정을 만든다
#   Prometheus          : 메트릭 수집·저장·조회(PromQL)
#   Grafana             : 대시보드 (Prometheus 데이터 소스와 쿠버네티스 대시보드가 미리 등록된다)
#   node-exporter       : 노드 CPU·메모리·디스크 (DaemonSet, 모든 노드)
#   kube-state-metrics  : Deployment·파드 등 쿠버네티스 오브젝트 상태
#
# 테라폼과 Argo CD의 역할 분담
#   테라폼  : 모니터링 스택과 CRD (이 파일)
#   Argo CD : 앱 메트릭 수집 대상 선언(PodMonitor) ← tf-apps 저장소의 gitops/web-monitor.yaml
#
# 네트워크: 모든 노드에 EKS 클러스터 보안 그룹이 붙어 있어(eks.tf) 노드 간 통신이 허용된다.
#           그래서 수집 포트(9100, 9113, 10250 등)를 위한 보안 그룹 규칙을 추가하지 않는다.
# 접속    : Argo CD처럼 ClusterIP로만 두고 kubectl port-forward로 연다(outputs.tf의 grafana_*, prometheus_* 출력).
# =============================================================================

locals {
  monitoring_namespace = "monitoring"

  # Argo CD가 was-a 노드를 쓰므로(argocd.tf) 모니터링 파드는 web 노드에 둔다.
  monitoring_node_selector = { tier = "web" }
}

resource "helm_release" "monitoring" {
  name             = "monitoring" # 서비스 이름의 접두사가 된다(monitoring-grafana 등, outputs.tf)
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = var.monitoring_chart_version
  namespace        = local.monitoring_namespace
  create_namespace = true

  wait    = true
  timeout = 600

  values = [yamlencode({
    # EKS 컨트롤 플레인은 AWS가 관리하므로 아래 구성 요소는 이 방식으로 수집할 수 없다.
    # kube-proxy는 메트릭을 기본적으로 127.0.0.1에만 열어 다른 파드에서 수집할 수 없다.
    # 켜 두면 수집 대상이 없거나 DOWN이 되어 불필요한 경고가 발생한다.
    kubeControllerManager = { enabled = false }
    kubeScheduler         = { enabled = false }
    kubeEtcd              = { enabled = false }
    kubeProxy             = { enabled = false }

    # 알림(Slack, 이메일 등)을 실습할 때 켠다.
    alertmanager = { enabled = false }

    prometheusOperator   = { nodeSelector = local.monitoring_node_selector }
    "kube-state-metrics" = { nodeSelector = local.monitoring_node_selector }

    # admin 암호는 차트가 무작위로 만들어 Secret monitoring-grafana에 저장한다.
    grafana = {
      nodeSelector = local.monitoring_node_selector

      # 기본 대시보드의 표시 시간대. 차트 기본값은 utc이고, browser로 두면 접속한 PC의 시간대를 따른다.
      defaultDashboardsTimezone = "Asia/Seoul"

      # 추가 대시보드: JSON 파일(dashboards/)을 Grafana에 파일로 등록한다.
      # UI에서 Import하거나 고친 대시보드는 PVC가 없어 파드가 교체되면 사라지므로 여기서 선언한다.
      dashboardProviders = {
        "dashboardproviders.yaml" = {
          apiVersion = 1
          providers = [{
            name            = "grafana-com"
            orgId           = 1
            folder          = "Grafana.com" # Grafana에서 대시보드가 들어갈 폴더
            type            = "file"
            disableDeletion = false
            editable        = true
            options         = { path = "/var/lib/grafana/dashboards/grafana-com" }
          }]
        }
      }

      # 키("grafana-com")는 위 provider 이름과 같아야 한다.
      dashboards = {
        "grafana-com" = {
          # 원본: https://grafana.com/grafana/dashboards/162-kubernetes-pod-monitoring/
          # 원본은 2017년 무렵의 메트릭 이름을 써서 패널에 데이터가 나오지 않는다.
          #   node-exporter v0.16+ : node_memory_MemTotal → node_memory_MemTotal_bytes, node_cpu → node_cpu_seconds_total,
          #                          node_filesystem_size → node_filesystem_size_bytes (device="rootfs"는 더 이상 없음)
          #   cAdvisor 레이블      : io_kubernetes_container_name, kubernetes_pod_name → namespace, pod
          # 그래서 쿼리를 고친 JSON을 저장소에 두고 불러온다(gnetId로 내려받지 않는다).
          "k8s-pod-monitoring" = {
            json = file("${path.module}/dashboards/kubernetes-cluster-monitoring.json")
          }
        }
      }
    }

    prometheus = {
      prometheusSpec = {
        nodeSelector = local.monitoring_node_selector

        # 기본값(true)이면 release=monitoring 레이블이 있는 모니터만 수집한다.
        # false로 두어 tf-apps gitops/의 PodMonitor 등 모든 네임스페이스의 모니터·규칙을 수집한다.
        serviceMonitorSelectorNilUsesHelmValues = false
        podMonitorSelectorNilUsesHelmValues     = false
        ruleSelectorNilUsesHelmValues           = false

        # 실습용 저장소: emptyDir이므로 Prometheus 파드가 교체되면 데이터가 사라진다.
        # 보존하려면 EBS CSI 드라이버(애드온 + IAM 역할)를 추가하고 volumeClaimTemplate으로 바꾼다.
        retention     = var.prometheus_retention
        retentionSize = "4GB" # sizeLimit보다 작게 두어 파드가 축출되기 전에 오래된 데이터를 지운다
        storageSpec   = { emptyDir = { sizeLimit = "5Gi" } }

        # t3.medium(메모리 4GiB)에 맞춘 값
        resources = {
          requests = { cpu = "200m", memory = "512Mi" }
          limits   = { memory = "1Gi" }
        }
      }
    }
  })]

  # 노드가 있어야 파드가 뜨고, destroy 때 노드보다 먼저 삭제된다.
  depends_on = [
    aws_eks_node_group.this,
    aws_route_table_association.private, # 이미지 pull(quay.io, docker.io 등)에 NAT 경로 필요
  ]
}
