# Prometheus Exporters installer

A small set of scripts and `systemd` unit files that install, run and keep up to date the three most commonly used Prometheus exporters on a single Linux host:

- **Node Exporter** — host metrics (CPU, memory, disk, network, filesystem, etc.);
- **cAdvisor** — container and Docker daemon metrics;
- **Blackbox Exporter** — external probing of endpoints over HTTP/HTTPS/TCP/ICMP/DNS/gRPC.

**Languages doc:** [English](#english) · [Русский](#русский)

---

## English

The repository contains a script for a fast, automated installation of the basic Prometheus exporters on a Linux server. Prometheus itself is **not** installed or configured here — only the exporters are deployed. The exporters listen on their standard ports, so metrics collection can start immediately after installation.

The installation is idempotent: the script can be re-run to update a working installation without the risk of breaking anything.

All exporters use the latest stable version, `latest`.

### Repository contents

| File                                                     | Description                                                                                                                              |
| -------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| [`install.sh`](install.sh)                               | The main (and only) installer. Must be run as `root`. Idempotent: safe to re-run for updates.                                            |
| [`node-exporter.service`](node-exporter.service)         | `systemd` unit for Node Exporter. Runs `/usr/local/bin/node_exporter/node_exporter` as the unprivileged `node_exporter` user.            |
| [`cadvisor.service`](cadvisor.service)                   | `systemd` unit for cAdvisor. Runs `ghcr.io/google/cadvisor:latest` in Docker with host filesystems mounted read-only and `--privileged`. |
| [`blackbox-exporter.service`](blackbox-exporter.service) | `systemd` unit for Blackbox Exporter. Runs `prom/blackbox-exporter:latest` in Docker with a 64 MB memory limit.                          |

### What the installer does

`install.sh` performs the installation and aborts if any error occurs (`set -e`):

1. Verifies that it is running as `root` and that all required utilities are present (`dirname`, `curl`, `grep`, `cut`, `sed`, `head`, `wget`, `tar`, `mktemp`, `cmp`, `systemctl`, `useradd`, `id`, `chown`, `chmod`, `cp`, `mkdir`, `rm`).
2. Checks for the Docker CLI (`/usr/bin/docker`) and the `docker.service` unit.
3. Checks that all three unit files are available: either next to the script, or already installed in `/etc/systemd/system`.
4. Asks the GitHub API for the latest `node_exporter` release and extracts the `linux-amd64` tarball URL and its version. Checks the installed version and updates it if necessary.
5. Creates the system user `node_exporter` if it does not exist yet and grants permissions.
6. Installs the unit files into `/etc/systemd/system`. A file is copied only when it is missing or differs from the repository version (`cmp`), so an already installed unit that has no counterpart in the repository is left untouched.
7. Runs `systemctl daemon-reload` only if at least one unit file was added or changed.
8. Enables and starts all three services and restarts them if they were updated and were already running.
9. Prints the `systemctl status` output for `node-exporter`, `cadvisor` and `blackbox-exporter`.

### Requirements

- A Linux distribution with `systemd`, **Docker Engine**, `x86_64` architecture.
- Access to `api.github.com`, `github.com`, `ghcr.io` and `docker.io`.
- Basic utilities: `curl`, `wget`, `tar`, `grep`, `sed`, `cut`, `cmp`.

### Exposed endpoints

| Exporter          | Service                     | Port   | Endpoints                                      |
| ----------------- | --------------------------- | ------ | ---------------------------------------------- |
| Node Exporter     | `node-exporter.service`     | `9100` | `/metrics` (default flags, listens on `:9100`) |
| cAdvisor          | `cadvisor.service`          | `8080` | `/metrics`, `/healthz`, `/containers`          |
| Blackbox Exporter | `blackbox-exporter.service` | `9115` | `/metrics`, `/probe`                           |

### Installation and updating

```bash
git clone <repository-url> Prometheus-exporters
cd Prometheus-exporters
sudo ./install.sh
```

If any required utility or Docker is missing, the script prints an error message and exits without making any changes.

### Uninstall

```bash
sudo systemctl disable --now node-exporter cadvisor blackbox-exporter
sudo rm -f /etc/systemd/system/node-exporter.service \
           /etc/systemd/system/cadvisor.service \
           /etc/systemd/system/blackbox-exporter.service
sudo systemctl daemon-reload
sudo rm -rf /usr/local/bin/node_exporter
sudo userdel node_exporter
sudo docker rm -f cadvisor blackbox-exporter 2>/dev/null || true
```

Docker containers created by the units use `--rm`, so they are removed automatically when the service stops; the last command only cleans up leftovers.

### Limitations and notes

- The script does not configure firewall rules: ports `9100`, `8080` and `9115` are published on all interfaces, so if the host is reachable from untrusted networks, restrict access with `iptables`/`nftables`/`firewalld`.
- The script does not verify the SHA256 checksum of the downloaded Node Exporter archive — only the version reported by the binary itself is checked.

---

## Русский

### Назначение

Скрипт для автоматической, быстрой установки на Linux-сервер базовых экспортеров для Prometheus. Сам Prometheus здесь **не** устанавливается и не настраивается — разворачиваются только экспортёры. Экспортеры слушают свой стандартный порты, сбор метрик можно начинать сразу после установки.

Установка идемпотентна: скрипт можно запускать повторно для обновления уже работающей инсталляции без риска что-то сломать. 

Для всех экспортеров используется последняя стабильная версия `latest`.

### Состав репозитория

| Файл                                                     | Описание                                                                                                                                                         |
| -------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`install.sh`](install.sh)                               | Основной (и единственный) установщик. Запускается от `root`. Идемпотентен — безопасен для повторного запуска при обновлении.                                     |
| [`node-exporter.service`](node-exporter.service)         | Юнит `systemd` для Node Exporter. Запускает `/usr/local/bin/node_exporter/node_exporter` от непривилегированного пользователя `node_exporter`.                   |
| [`cadvisor.service`](cadvisor.service)                   | Юнит `systemd` для cAdvisor. Запускает `ghcr.io/google/cadvisor:latest` в Docker с монтированием в  read-only файловыми системами хоста и флагом `--privileged`. |
| [`blackbox-exporter.service`](blackbox-exporter.service) | Юнит `systemd` для Blackbox Exporter. Запускает `prom/blackbox-exporter:latest` в Docker с ограничением памяти 64 МБ.                                            |

### Что делает установщик

`install.sh` выполняет установку и прерывается если возникли ошибки (`set -e`):

1. Проверяет, что скрипт запущен от `root`, и что в системе есть все необходимые утилиты (`dirname`, `curl`, `grep`, `cut`, `sed`, `head`, `wget`, `tar`, `mktemp`, `cmp`, `systemctl`, `useradd`, `id`, `chown`, `chmod`, `cp`, `mkdir`, `rm`).
2. Проверяет наличие Docker CLI (`/usr/bin/docker`) и юнита `docker.service` .
3. Проверяет, что все три unit-файла доступны: либо рядом со скриптом, либо уже установлены в `/etc/systemd/system`.
4. Запрашивает у GitHub API последний релиз `node_exporter`, извлекает ссылку на архив `linux-amd64` и номер версии. Проверяет установленную версию и если необходимо - обновляет.
5. Создаёт системного пользователя `node_exporter` если его еще нет и выдает права.
6. Устанавливает unit-файлы в `/etc/systemd/system`. Файл копируется только если он отсутствует или отличается от версии в репозитории (`cmp`), поэтому уже установленный юнит, которого нет в репозитории, остаётся без изменений.
7. Выполняет `systemctl daemon-reload` если хотя бы один unit-файл был добавлен или изменён.
8. Включает и запускает все три сервиса, перезапускает их если они были обновлены и запущены. 
9. Выводит результат `systemctl status` для `node-exporter`, `cadvisor` и `blackbox-exporter`.

### Требования

- Linux-дистрибутив с `systemd`, **Docker Engine**, Архитектура `x86_64`.
- наличие доступа к `api.github.com`, `github.com`, `ghcr.io` и `docker.io`.
- Базовые утилиты: `curl`, `wget`, `tar`, `grep`, `sed`, `cut`, `cmp`.

### Открываемые порты

| Экспортёр         | Сервис                      | Порт   | Эндпоинты                                                   |
| ----------------- | --------------------------- | ------ | ----------------------------------------------------------- |
| Node Exporter     | `node-exporter.service`     | `9100` | `/metrics` (запуск с флагами по умолчанию, слушает `:9100`) |
| cAdvisor          | `cadvisor.service`          | `8080` | `/metrics`, `/healthz`, `/containers`                       |
| Blackbox Exporter | `blackbox-exporter.service` | `9115` | `/metrics`, `/probe`                                        |

### Установка и обновление

```bash
git clone <repository-url> Prometheus-exporters
cd Prometheus-exporters
sudo ./install.sh
```

Если не хватает какой-либо утилиты или Docker, скрипт выводит сообщение об ошибке и завершается, ничего не изменяя.

### Удаление

```bash
sudo systemctl disable --now node-exporter cadvisor blackbox-exporter
sudo rm -f /etc/systemd/system/node-exporter.service \
           /etc/systemd/system/cadvisor.service \
           /etc/systemd/system/blackbox-exporter.service
sudo systemctl daemon-reload
sudo rm -rf /usr/local/bin/node_exporter
sudo userdel node_exporter
sudo docker rm -f cadvisor blackbox-exporter 2>/dev/null || true
```

Контейнеры, создаваемые юнитами, запускаются с флагом `--rm` и удаляются автоматически при остановке сервиса; последняя команда лишь убирает возможные остатки.

### Ограничения и замечания

- Скрипт не настраивает правила firewall: порты `9100`, `8080` и `9115` публикуются на всех интерфейсах, поэтому при доступе из недоверенных сетей ограничьте доступ средствами `iptables`/`nftables`/`firewalld`.
- Скрипт не проверяет SHA256-контрольную сумму скачанного архива Node Exporter — контролируется только версия, которую сообщает сам бинарник.
