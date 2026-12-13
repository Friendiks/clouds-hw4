# ДЗ-4 Облака

**Ипатов Андрей**  
**Ожидаемая оценка:** 8 основных баллов + 2 бонуса за Terraform (уровни 6 и 8).

## 4 балла регистрация

Зарегистрировался в Yandex Cloud и вошёл в консоль.

![Консоль Yandex Cloud](screenshots/01-console.png)

## 6 баллов сеть, подсеть и ВМ

Создал сеть `hw4-network` и подсеть `hw4-subnet` (`10.10.0.0/24`, зона `ru-central1-a`). Использовал Ubuntu 24.04 LTS. На каждой ВМ: 2 vCPU (20% гарантированной доли), 1 ГиБ RAM, диск 10 ГиБ.

![Сеть](screenshots/02-network.png)

![Подсеть](screenshots/03-subnet.png)

| ВМ | Внутренний IPv4 | Публичный IPv4 |
|---|---|---|
| `vm-1` | 10.10.0.10 | нет |
| `vm-2` | 10.10.0.11 | нет |
| `test-vm` | 10.10.0.20 | 89.169.143.150 |

![Список виртуальных машин](screenshots/04-instances.png)

<details>
<summary>Настройки сетевых интерфейсов трёх ВМ</summary>

![test-vm](screenshots/05-test-vm.png)

![vm-1](screenshots/06a-vm-1.png)

![vm-2](screenshots/06b-vm-2.png)

</details>

Подключился к `test-vm` по SSH. Здесь и далее приведены фрагменты фактического вывода терминала от 13.12.2026; пропуски обозначены явно.

```text
friendiks@Andreys-MacBook-Air hw4-terraform % ssh ubuntu@"$TEST_IP"
Welcome to Ubuntu 24.04.5 LTS (GNU/Linux 6.8.0-151-generic x86_64)
[... пропущены строки ...]
ubuntu@test-vm:~$ hostname
test-vm
ubuntu@test-vm:~$ ip -brief address
lo               UNKNOWN        127.0.0.1/8 ::1/128 
eth0             UP             10.10.0.20/24 metric 100 fe80::d20d:7fff:fedb:1fd2/64 
ubuntu@test-vm:~$ exit
logout
Connection to 89.169.143.150 closed.
```

## 8 баллов балансировщик

Поднял два HTTP-сервиса на Python с использованием [кода из репозитория курса](https://github.com/Nikfilk2030/missing_semester_hse_cs/blob/main/2026/amcs/year_1/hw_4/code/simple_web/server.py). Сервисы автоматически запускаются через cloud-init и systemd. Внешний Application Load Balancer `hw4-alb` принимает HTTP на `89.169.142.178:80`, HTTP-роутер направляет запросы в группу бэкендов на TCP 8080. Алгоритм Round Robin.

```mermaid
flowchart TD
  C[Клиент]
  subgraph VPC[hw4-network / hw4-subnet 10.10.0.0/24]
    L[hw4-alb / 89.169.142.178:80]
    R[hw4-router / hw4-backends / hw4-targets]
    A[vm-1 / 10.10.0.10:8080]
    B[vm-2 / 10.10.0.11:8080]
    T[test-vm / 10.10.0.20]
    L --> R
    R -->|HTTP и health check| A
    R -->|HTTP и health check| B
    T -->|SSH 22| A
    T -->|SSH 22| B
    T -. запрет TCP 8080 .-> A
    T -. запрет TCP 8080 .-> B
  end
  C -->|HTTP 80| L
  C -->|SSH 22 только с IP администратора| T
```

![Балансировщик](screenshots/11-alb.png)

![Целевая группа](screenshots/12-targets.png)

Health checks: HTTP `/health`, порт 8080, интервал 5 секунд, таймаут 2 секунды, пороги работоспособности и неработоспособности по 2 проверки.

![Настройки health checks](screenshots/13-healthcheck-config.png)

### Сетевые правила

| Группа | Входящий порт | Источник |
|---|---:|---|
| `hw4-alb-sg` | TCP 80 | 0.0.0.0/0 |
| `hw4-alb-sg` | TCP 30080 | Проверки узлов балансировщика |
| `hw4-backend-sg` | TCP 8080 | Только `hw4-alb-sg` |
| `hw4-backend-sg` | TCP 22 | Только `hw4-test-sg` |
| `hw4-test-sg` | TCP 22 | Только IPv4 администратора (/32) |

![Правила доступа к бэкендам](screenshots/09-backend-sg.png)

<details>
<summary>Остальные группы безопасности</summary>

![Список групп](screenshots/07-security-groups.png)

![Правила test-vm](screenshots/08-test-sg.png)

![Правила ALB](screenshots/10-alb-sg.png)

</details>

### Проверка сервисов

```text
friendiks@Andreys-MacBook-Air hw4-terraform % ssh -J ubuntu@"$TEST_IP" ubuntu@10.10.0.10 \
  'hostname; ip -brief address; systemctl is-active hw4-web; curl http://localhost:8080/health'
The authenticity of host '10.10.0.10 (<no hostip for proxy command>)' can't be established.
ED25519 key fingerprint is: SHA256:9sILaCD3IkVhEp22EQWpsdLHBsHHrxv9Mr36dc+9SJQ
This key is not known by any other names.
Are you sure you want to continue connecting (yes/no/[fingerprint])? yes
Warning: Permanently added '10.10.0.10' (ED25519) to the list of known hosts.
vm-1
lo               UNKNOWN        127.0.0.1/8 ::1/128 
eth0             UP             10.10.0.10/24 metric 100 fe80::d20d:18ff:fe13:d70f/64 
active
  % Total    % Received % Xferd  Average Speed   Time    Time     Time  Current
                                 Dload  Upload   Total   Spent    Left  Speed
100    36  100    36    0     0   1853      0 --:--:-- --:--:-- --:--:-- 36000{"status": "ok", "hostname": "vm-1"}
friendiks@Andreys-MacBook-Air hw4-terraform % ssh -J ubuntu@"$TEST_IP" ubuntu@10.10.0.11 \
  'hostname; ip -brief address; systemctl is-active hw4-web; curl http://localhost:8080/health'
The authenticity of host '10.10.0.11 (<no hostip for proxy command>)' can't be established.
ED25519 key fingerprint is: SHA256:8Os7jD7G3nCSBzJ2QawhJDXzwZVHiqiZFWFIT7t8tgc
This key is not known by any other names.
Are you sure you want to continue connecting (yes/no/[fingerprint])? yes
Warning: Permanently added '10.10.0.11' (ED25519) to the list of known hosts.
vm-2
lo               UNKNOWN        127.0.0.1/8 ::1/128 
eth0             UP             10.10.0.11/24 metric 100 fe80::d20d:32ff:fe9a:c03c/64 
active
  % Total    % Received % Xferd  Average Speed   Time    Time     Time  Current
                                 Dload  Upload   Total   Spent    Left  Speed
100    36  100    36    0     0   5901      0 --:--:-- --:--:-- --:--:-- 36000{"status": "ok", "hostname": "vm-2"}
```

### Проверка 1 балансировка запросов

Отправил 20 запросов на публичный адрес ALB: 11 ответов от `vm-1` и 9 от `vm-2`.

```text
friendiks@Andreys-MacBook-Air hw4-terraform % for i in {1..20}; do
  curl -fsS --max-time 5 "http://$ALB_IP/"
  echo
done
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-1", "hostname": "vm-1"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
```

### Проверка 2 отказоустойчивость

Остановил сервис на `vm-1`. После этого все 20 запросов обслужила `vm-2`, ошибок curl не было. Затем восстановил сервис на первой ВМ.

```text
friendiks@Andreys-MacBook-Air hw4-terraform % ssh -J ubuntu@"$TEST_IP" ubuntu@10.10.0.10 \
  'sudo systemctl stop hw4-web; systemctl is-active hw4-web'
inactive
[... пропущены строки ...]
friendiks@Andreys-MacBook-Air hw4-terraform % yc alb load-balancer target-states hw4-alb \
  --target-group-name hw4-targets \
  --backend-group-name hw4-backends
+------------+
|  ADDRESS   |
+------------+
| 10.10.0.10 |
| 10.10.0.11 |
+------------+
[... пропущены строки ...]
friendiks@Andreys-MacBook-Air hw4-terraform % for i in {1..20}; do                        
  curl -fsS --max-time 5 "http://$ALB_IP/"
  echo
done
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
{"message": "Hello from vm-2", "hostname": "vm-2"}
friendiks@Andreys-MacBook-Air hw4-terraform % ssh -J ubuntu@"$TEST_IP" ubuntu@10.10.0.10 \
  'sudo systemctl start hw4-web; systemctl is-active hw4-web'
active
```

CLI в момент отказа показал адреса целей без статусов. Ниже зафиксировано состояние после восстановления: обе цели `HEALTHY`.

![Обе цели здоровы](screenshots/14-healthy-targets.png)

### Проверка 3 прямой доступ запрещён

С `test-vm` попытался подключиться напрямую к обоим работающим HTTP-сервисам. Оба запроса завершились таймаутом `curl (28)`. Публичных IP у бэкендов нет (см. список ВМ выше).

```text
friendiks@Andreys-MacBook-Air hw4-terraform % ssh ubuntu@"$TEST_IP"
Welcome to Ubuntu 24.04.5 LTS (GNU/Linux 6.8.0-151-generic x86_64)
[... пропущены строки ...]
ubuntu@test-vm:~$ hostname
ip -brief address
curl -v --connect-timeout 3 --max-time 5 \
  http://10.10.0.10:8080/
curl -v --connect-timeout 3 --max-time 5 \
  http://10.10.0.11:8080/
test-vm
lo               UNKNOWN        127.0.0.1/8 ::1/128 
eth0             UP             10.10.0.20/24 metric 100 fe80::d20d:7fff:fedb:1fd2/64 
*   Trying 10.10.0.10:8080...
* ipv4 connect timeout after 3000ms, move on!
* Failed to connect to 10.10.0.10 port 8080 after 3002 ms: Timeout was reached
* Closing connection
curl: (28) Failed to connect to 10.10.0.10 port 8080 after 3002 ms: Timeout was reached
*   Trying 10.10.0.11:8080...
* ipv4 connect timeout after 3000ms, move on!
* Failed to connect to 10.10.0.11 port 8080 after 3002 ms: Timeout was reached
* Closing connection
curl: (28) Failed to connect to 10.10.0.11 port 8080 after 3002 ms: Timeout was reached
ubuntu@test-vm:~$ exit
logout
Connection to 89.169.143.150 closed.
```

## Terraform 2 дополнительных балла

Инфраструктура создана через Terraform: сеть, подсеть, три группы безопасности, три ВМ, целевая группа, группа бэкендов, HTTP-роутер, virtual host и ALB всего 13 объявленных ресурсов. При первом применении конфигурации возникла квота HDD. После замены диска `vm-1` на SSD оставшиеся пять ресурсов успешно создались.

<details>
<summary>Фактический вывод Terraform</summary>

```text
Terraform has been successfully initialized!
[... пропущены строки ...]
friendiks@Andreys-MacBook-Air hw4-terraform % terraform fmt
terraform validate
Success! The configuration is valid.
[... пропущены строки ...]
Plan: 13 to add, 0 to change, 0 to destroy.
```

```text
friendiks@Andreys-MacBook-Air hw4-terraform % sed -i '' '/resource "yandex_compute_instance" "backend" {/,/^}/s/"network-hdd"/each.key == "vm-1" ? "network-ssd" : "network-hdd"/' main.tf
terraform fmt
terraform validate
Success! The configuration is valid.
[... пропущены строки ...]
Plan: 5 to add, 0 to change, 0 to destroy.
[... пропущены строки ...]
friendiks@Andreys-MacBook-Air hw4-terraform % terraform apply hw4.tfplan
yandex_compute_instance.backend["vm-1"]: Creating...
yandex_compute_instance.backend["vm-1"]: Still creating... [00m10s elapsed]
yandex_compute_instance.backend["vm-1"]: Still creating... [00m20s elapsed]
yandex_compute_instance.backend["vm-1"]: Still creating... [00m30s elapsed]
yandex_compute_instance.backend["vm-1"]: Creation complete after 37s [id=fhmo2fbgv948k6ltspq7]
yandex_alb_target_group.hw: Creating...
yandex_alb_target_group.hw: Creation complete after 0s [id=ds7nah3tc9a6u1a2lb5m]
yandex_alb_backend_group.hw: Creating...
yandex_alb_backend_group.hw: Creation complete after 1s [id=ds7cggfvno4kvj8jsna3]
yandex_alb_virtual_host.hw: Creating...
yandex_alb_virtual_host.hw: Creation complete after 1s [id=ds7i887ikfv1vt9eg4iu/hw4-host]
[... пропущены строки ...]
yandex_alb_load_balancer.hw: Creation complete after 6m59s [id=ds790ap1fhjrjcndu09r]
Apply complete! Resources: 5 added, 0 changed, 0 destroyed.
Outputs:
alb_id = "ds790ap1fhjrjcndu09r"
backend_private_ips = {
  "vm-1" = "10.10.0.10"
  "vm-2" = "10.10.0.11"
}
subnet_cidr = "10.10.0.0/24"
test_private_ip = "10.10.0.20"
test_public_ip = "89.169.143.150"
[... пропущены строки ...]
friendiks@Andreys-MacBook-Air hw4-terraform % export TEST_IP="$(terraform output -raw test_public_ip)"
export ALB_IP="$(yc alb load-balancer get hw4-alb \
  --format json \
  --jq '.listeners[0].endpoints[0].addresses[0].external_ipv4_address.address')"
echo "Test VM: $TEST_IP"
echo "Load Balancer: $ALB_IP"
Test VM: 89.169.143.150
Load Balancer: 89.169.142.178
```

</details>

### Воспроизведение

Необходимы Yandex Cloud CLI, Terraform, активное облако и SSH-ключ. Сначала выполнить авторизацию и задать параметры в терминале из корня репозитория:

```bash
yc init
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
[ -f ~/.ssh/id_ed25519.pub ] || ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519
export TF_VAR_admin_cidr="$(curl -4fsS https://api.ipify.org)/32"
export TF_CLI_CONFIG_FILE="$PWD/terraform-cli.rc"
terraform init
terraform validate
terraform plan
terraform apply
terraform output
```

При использовании другого SSH-ключа задать `TF_VAR_ssh_public_key_path`. После демонстрации удалить созданные ресурсы:

```bash
terraform plan -destroy
terraform destroy
```

Файлы: [main.tf](main.tf), [server.py](server.py), [web.service.tftpl](web.service.tftpl). 
