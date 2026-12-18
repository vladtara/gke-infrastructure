# GKE з Terraform і GCS

[Карта ресурсів](MAP.md) · [Модуль GKE](https://github.com/vladtara/tf-google-gke-cluster)
· [Змінні](terraform/vars.tfvars)

У `terraform/` описано zonal GKE у `us-central1-c` із двома `e2-standard-2`.
У `bucket/` окремо описано GCS bucket для state. Приклади з уроку 7.3
(конспект с. 1–2, `week7/3.txt`, рядки 86, 103–110) охоплюють модулі,
планування й віддалений стан. Урок 7.2, рядки 15–16, присвячено Infracost.

## Локальна перевірка без витрат

Потрібні Linux amd64, Python 3, Git, Rune, curl, unzip, tar, jq, Docker,
kubectl та Flux CLI 2.9.5. Для kind залиште 2 CPU, 3 ГіБ RAM і 5 ГіБ диска.
Для отримання публічних модулів, провайдерів та образів потрібен інтернет.

```bash
git clone https://github.com/vladtara/gke-infrastructure.git
cd gke-infrastructure
rune preview
rune analyze
rune check
rune plan
rune run
rune status
rune verify
```

`rune preview` перевіряє формат і валідність обох конфігурацій, плани
з порожнім станом, обмеження змінних та Infracost. Для GKE в окремій
копії використовується локальний backend. Приклад project ID та несправжній
токен призначені лише для плану без refresh. Перевірка не підтверджує
доступ до Google Cloud, наявність квот чи права IAM.

`rune plan` показує локальний план OpenTofu. Очікуйте один кластер
`np-gke-infrastructure`. `rune run` встановлює Flux і емулятор GCS,
перевіряє перенесення та читання тестового state через Terraform.
`rune destroy` видаляє лише локальний kind-кластер.

## Оцінка

Infracost CLI 0.10.54 читає JSON плану через локальний каталог цін
[попередньої лабораторної](https://github.com/vladtara/tf-google-gke-cluster/tree/60116351877b7dc57d94d3ed2b4e1c78876fc371).
Для 730 годин на місяць, без кредитів, знижок, мережі та логів очікується
приблизно **180,84 USD**. Знімок цін для Iowa станом на 18.12.2026 наведено нижче.

| Ресурс | Тариф | USD/місяць |
| --- | ---: | ---: |
| [Два вузли](https://cloud.google.com/products/compute/pricing/general-purpose) | 0,06701142 USD/год кожен | 97,84 |
| [Диски](https://cloud.google.com/compute/disks-image-pricing) | 100 GiB × 0,10 USD | 10,00 |
| [Керування GKE](https://cloud.google.com/kubernetes-engine/pricing) | 0,10 USD/год | 73,00 |

Зберігання state, версії об’єктів та операції GCS оплачуються окремо.
Перевіряйте актуальні тарифи перед створенням ресурсів.

## Окремий запуск у GCP

Ці команди створюють платні ресурси. Використовуйте виділений проєкт
із billing, увімкненими API Compute Engine, Kubernetes Engine та Cloud Storage,
доступом до default VPC та квотами на дві VM і тимчасовий bootstrap pool.
Потрібні права на керування GKE і bucket, доступ до вузлового service account
та `gke-gcloud-auth-plugin`. Переконайтеся, що активний акаунт має потрібні
права. У Cloud Shell використовуйте доступні облікові дані середовища.
Локально для Application Default Credentials можна виконати
`gcloud auth login --update-adc`.

### 1. Перевірте GKE з локальним станом

```bash
export PROJECT_ID="your-real-project-id"
export GKE_BACKEND=local
rune gcp-plan
# Перевірте проєкт, зону, два ресурси та кількість вузлів.
rune gcp-apply
rune gcp-verify
rune gcp-destroy
```

Rune зберігає переглянутий план і виконує `terraform apply` після
підтвердження. Перевірка читає `terraform show -json` без друку секретів,
запитує Kubernetes API та звіряє кількість Ready-вузлів пулу `workers`.
Завершіть destroy перед повторним створенням кластера.

### 2. Перенесіть наступне розгортання в GCS

```bash
rune gcp-bucket
export GKE_BACKEND=gcs
rune gcp-plan
rune gcp-apply
rune gcp-verify
rune gcp-destroy
```

Bucket створюється окремим Terraform root. Перевірте його назву й план
перед підтвердженням. Для порожнього стану другого циклу Rune виконує
`terraform init -backend-config="bucket=${PROJECT_ID}-np-gke-tfstate"`.
Ключ об’єкта — `terraform/state/default.tfstate`. Для вже наявної
інфраструктури з непорожнім локальним state потрібна окрема
[міграція стану](https://developer.hashicorp.com/terraform/language/backend/gcs).
Не запускайте друге створення для наявного кластера.

### Захист стану та очищення

- Модуль закріплено на [коміті 4f47aec](https://github.com/vladtara/tf-google-gke-cluster/commit/4f47aeca02e9f9327d64eeb5de2fecc560198ab1).
  Тільки цей тимчасовий кластер отримує `GKE_DELETION_PROTECTION = false`.
  Провайдер попереджає про застарілий параметр `remove_default_node_pool`
  у модулі. Постійні вузли належать окремому пулу.
- Bucket має versioning, uniform bucket-level access, public access prevention
  та `prevent_destroy`. Надавайте ADC доступ до об’єктів лише цього bucket.
  Перевірте успадковані права IAM і ввімкніть Cloud Audit Logs Data Access
  для аудиту читання та запису. Не видавайте публічний доступ.
- State і план можуть містити токени з модуля автентифікації. Не публікуйте
  їх, `.state/`, kubeconfig чи ключі. Збережіть зашифровану резервну копію
  локального state bucket і першого циклу до очищення робочого каталогу.
- Якщо apply перервався, залиште той самий `PROJECT_ID` і `GKE_BACKEND`,
  звірте стан через `rune gcp-plan`, потім завершіть або скасуйте розгортання.
  `rune gcp-destroy` не видаляє bucket і попередні версії. Вони можуть
  надалі оплачуватися. Видаляйте їх лише після підтвердження, що state уже
  не потрібний для керування ресурсами або відновлення.

## Діагностика локального стенда

За помилок синхронізації запустіть `rune status`, після виправлень —
`rune sync` та `rune verify`. Для відкату маніфестів відновіть відому
працездатну ревізію `releases/` і повторіть синхронізацію. Тестовий
`terraform_data` проходить apply, show, міграцію у локальний емулятор,
перевірку ідентифікатора і destroy. Після видалення перевіряються порожні
списки ресурсів і outputs. CI перевіряє план і конфігурацію Flux без доступу до кластерів.

## Flux для kbot

[Terraform root](flux/main.tf) використовує провайдер
[fluxcd/flux](https://registry.terraform.io/providers/fluxcd/flux/latest/docs/resources/bootstrap_git)
для bootstrap [GitOps](https://github.com/vladtara/kbot-flux) у вже перевірений
кластер. Тест на kind запускається з GitOps-репозиторію командою `rune run`.
Інсталяція на GKE окрема й потребує активного billing.

Після `rune gcp-verify` і **до** `rune gcp-destroy` залиште ті самі
`PROJECT_ID` та `GKE_BACKEND`. Потрібні gh з правом запису до kbot-flux,
kubectl та Flux CLI. Перевірте план на одну інсталяцію в `clusters/gke`.

```bash
export FLUX_TARGET=gke
rune flux-plan
rune flux-apply
export KUBECONFIG="$PWD/.state/gcp/$PROJECT_ID/$GKE_BACKEND/kubeconfig"
flux get all -A
kubectl -n np-kbot wait helmrelease/kbot --for=condition=Ready --timeout=5m
kubectl -n np-kbot rollout status deploy/kbot --timeout=2m
kubectl -n np-kbot exec deploy/kbot -- /kbot demo --once
```

Terraform спочатку отримує назву та зону з outputs GKE і перевіряє
контекст. Тимчасову змінну для Git надає gh. Контролери читають обидва
публічні репозиторії без токена. Окремий state bootstrap зберігається
локально в `.state/gcp/$PROJECT_ID/$GKE_BACKEND/flux`. Збережіть його
в захищеному сховищі до видалення інсталяції.

Для завершення лабораторної виконайте `rune flux-destroy`, потім
`rune gcp-destroy`. Видалення контролерів саме по собі може залишити
робоче навантаження у кластері. Git-історія і GCS bucket зберігаються.
