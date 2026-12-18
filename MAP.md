# Карта інфраструктури

```mermaid
flowchart TB
  subgraph Local["Локальна перевірка"]
    R[Rune] --> T[Terraform plan / без GCP]
    T --> C[Infracost / локальні тарифи]
    R --> K[OpenTofu / kind np-gke-infrastructure]
    K --> F[Flux Operator]
    R -->|port-forward| O[OCI registry :5000]
    O -->|digest| F
    F --> N[releases-crds / namespace]
    N --> A[releases-apps / fake-gcs-server]
    R -->|Terraform GCS backend через loopback| S[ClusterIP :4443]
    S --> A
  end
  subgraph Cloud["Окремий запуск у Google Cloud"]
    B[Terraform bucket / локальний state] --> G[GCS / versioning]
    M[Terraform / module.gke_cluster] -->|terraform/state| G
    M --> H[GKE / us-central1-c]
    H --> P[workers / 2 x e2-standard-2]
    P --> D[2 x 50 GiB pd-balanced]
  end
```

Локальний kubeconfig і state OpenTofu зберігаються в `.state/` та
`bootstrap/`. Flux керує namespace `np-gke-infrastructure`, Deployment
і Service емулятора. Registry у `flux-system` отримує тільки `releases/`.
Дані емулятора існують у пам’яті Pod. Тестовий об’єкт Terraform не містить
ключів і не використовує Google API.

У Google Cloud bucket має незалежний життєвий цикл. Знищення GKE не
видаляє стан або bucket. Облікові дані надходять через ADC, kubeconfig
хмарного кластера відокремлений від локального.
