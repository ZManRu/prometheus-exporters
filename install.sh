#!/bin/bash
set -e # Останавливать выполнение при любой ошибке

# Проверка прав суперпользователя
if [ "$EUID" -ne 0 ]; then
  echo "Пожалуйста, запустите скрипт от имени root (используйте sudo)"
  exit 1
fi

echo "==> Проверка необходимых команд..."
MISSING_COMMANDS=()
for COMMAND in dirname curl grep cut sed head wget tar mktemp cmp systemctl useradd id chown chmod cp mkdir rm; do
    if ! command -v "$COMMAND" >/dev/null 2>&1; then
        MISSING_COMMANDS+=("$COMMAND")
    fi
done

if [ "${#MISSING_COMMANDS[@]}" -gt 0 ]; then
    printf 'Ошибка: Не найдены необходимые команды: %s\n' "${MISSING_COMMANDS[*]}" >&2
    echo "Установите отсутствующие пакеты средствами пакетного менеджера вашей системы и запустите скрипт повторно." >&2
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# Переменные
INSTALL_DIR="/usr/local/bin/node_exporter"
SERVICE_FILE="node-exporter.service"
CADVISOR_SERVICE_FILE="cadvisor.service"
BLACKBOX_SERVICE_FILE="blackbox-exporter.service"
SYSTEMD_DIR="/etc/systemd/system"

if [ ! -x /usr/bin/docker ]; then
    echo "Ошибка: Не найден Docker CLI по пути /usr/bin/docker, необходимый для cadvisor.service и blackbox-exporter.service." >&2
    echo "Установите и настройте Docker Engine, затем запустите скрипт повторно." >&2
    exit 1
fi

DOCKER_UNIT_INFO=$(systemctl show --property=LoadState docker.service 2>&1) || {
    echo "Ошибка: Не удалось проверить docker.service через systemd:" >&2
    printf '%s\n' "$DOCKER_UNIT_INFO" >&2
    exit 1
}
if ! printf '%s\n' "$DOCKER_UNIT_INFO" | grep -q '^LoadState=loaded$'; then
    echo "Ошибка: docker.service не найден или недоступен в systemd; cadvisor.service и blackbox-exporter.service требуют Docker." >&2
    echo "Установите Docker Engine с systemd unit docker.service и запустите скрипт повторно." >&2
    exit 1
fi

for SERVICE_FILE_TO_CHECK in "$SERVICE_FILE" "$CADVISOR_SERVICE_FILE" "$BLACKBOX_SERVICE_FILE"; do
    if [ ! -f "$SCRIPT_DIR/$SERVICE_FILE_TO_CHECK" ] &&
        [ ! -e "$SYSTEMD_DIR/$SERVICE_FILE_TO_CHECK" ]; then
        echo "Ошибка: Не найден файл $SCRIPT_DIR/$SERVICE_FILE_TO_CHECK и отсутствует установленный $SYSTEMD_DIR/$SERVICE_FILE_TO_CHECK." >&2
        exit 1
    fi
done

echo "==> Получение ссылки на последнюю версию node_exporter..."
NODE_EXP_LINK=$(
    curl -fsSL https://api.github.com/repos/prometheus/node_exporter/releases/latest | \
    grep "browser_download_url.*linux-amd64.tar.gz" | \
    cut -d '"' -f 4
)

if [ -z "$NODE_EXP_LINK" ]; then
    echo "Ошибка: Не удалось получить ссылку на скачивание." >&2
    exit 1
fi

LATEST_VERSION=$(printf '%s\n' "$NODE_EXP_LINK" | sed -n 's/.*node_exporter-\([0-9][0-9.]*\)\.linux-amd64\.tar\.gz/\1/p')
if [ -z "$LATEST_VERSION" ]; then
    echo "Ошибка: Не удалось определить версию из ссылки $NODE_EXP_LINK." >&2
    exit 1
fi

get_installed_version() {
    if [ -x "$INSTALL_DIR/node_exporter" ]; then
        "$INSTALL_DIR/node_exporter" --version 2>&1 |
            sed -n 's/.*version \([^ ]*\).*/\1/p' |
            head -n 1
    fi
}

INSTALLED_VERSION=$(get_installed_version)
if [ "$INSTALLED_VERSION" = "$LATEST_VERSION" ]; then
    echo "==> node_exporter версии $INSTALLED_VERSION актуален; скачивание не требуется."
else
    if [ -n "$INSTALLED_VERSION" ]; then
        echo "==> Обнаружен node_exporter версии $INSTALLED_VERSION, последняя версия — $LATEST_VERSION."
    else
        echo "==> Исполняемый файл node_exporter отсутствует или версия не определена."
        echo "==> Последняя версия — $LATEST_VERSION."
    fi

    TEMP_DIR=$(mktemp -d)
    trap 'rm -rf "$TEMP_DIR"' EXIT

    echo "==> Скачивание node_exporter версии $LATEST_VERSION..."
    if ! wget -q --show-progress -O "$TEMP_DIR/node_exp.tar.gz" "$NODE_EXP_LINK"; then
        echo "Ошибка: Не удалось скачать файл $NODE_EXP_LINK." >&2
        exit 1
    fi

    mkdir -p "$TEMP_DIR/unpacked"
    tar xzf "$TEMP_DIR/node_exp.tar.gz" -C "$TEMP_DIR/unpacked" --strip-components=1
    if [ ! -x "$TEMP_DIR/unpacked/node_exporter" ]; then
        echo "Ошибка: В скачанном архиве отсутствует исполняемый файл node_exporter." >&2
        exit 1
    fi

    DOWNLOADED_VERSION=$("$TEMP_DIR/unpacked/node_exporter" --version 2>&1 |
        sed -n 's/.*version \([^ ]*\).*/\1/p' |
        head -n 1)
    if [ "$DOWNLOADED_VERSION" != "$LATEST_VERSION" ]; then
        echo "Ошибка: Скачана версия ${DOWNLOADED_VERSION:-неизвестна}, ожидалась $LATEST_VERSION." >&2
        exit 1
    fi

    echo "==> Установка node_exporter версии $DOWNLOADED_VERSION..."
    mkdir -p "$INSTALL_DIR"
    cp -a "$TEMP_DIR/unpacked/." "$INSTALL_DIR/"
fi

echo "==> Создание системного пользователя node_exporter..."
if ! id -u node_exporter >/dev/null 2>&1; then
    useradd --no-create-home --shell /bin/false node_exporter
    echo "Пользователь node_exporter создан."
else
    echo "Пользователь node_exporter уже существует."
fi

echo "==> Настройка прав доступа..."
if ! chown -R node_exporter:node_exporter "$INSTALL_DIR"; then
    echo "Ошибка: Не удалось изменить владельца $INSTALL_DIR." >&2
    exit 1
fi
if ! chmod +x "$INSTALL_DIR/node_exporter"; then
    echo "Ошибка: Не удалось настроить права на binary." >&2
    exit 1
fi

SYSTEMD_RELOAD_REQUIRED=0
NODE_EXPORTER_UNIT_CHANGED=0
CADVISOR_UNIT_CHANGED=0
BLACKBOX_UNIT_CHANGED=0

install_service_file() {
    SOURCE_FILE=$1
    SERVICE_NAME=$2
    SOURCE_PATH="$SCRIPT_DIR/$SOURCE_FILE"
    TARGET_FILE="$SYSTEMD_DIR/$SERVICE_NAME"

    if [ ! -f "$SOURCE_PATH" ]; then
        if [ -e "$TARGET_FILE" ]; then
            echo "==> Файл $SOURCE_PATH не найден; оставляем установленный $TARGET_FILE без изменений."
            return
        fi
        echo "Ошибка: Не найден ни файл $SOURCE_PATH, ни установленный $TARGET_FILE." >&2
        return 1
    fi

    if [ ! -e "$TARGET_FILE" ]; then
        echo "==> Файл $TARGET_FILE отсутствует; устанавливаем."
        cp "$SOURCE_PATH" "$TARGET_FILE"
        SYSTEMD_RELOAD_REQUIRED=1
        if [ "$SERVICE_NAME" = "node-exporter.service" ]; then
            NODE_EXPORTER_UNIT_CHANGED=1
        elif [ "$SERVICE_NAME" = "cadvisor.service" ]; then
            CADVISOR_UNIT_CHANGED=1
        else
            BLACKBOX_UNIT_CHANGED=1
        fi
    elif cmp -s "$SOURCE_PATH" "$TARGET_FILE"; then
        echo "==> Файл $TARGET_FILE актуален."
    else
        echo "==> Файл $TARGET_FILE устарел; обновляем."
        cp "$SOURCE_PATH" "$TARGET_FILE"
        SYSTEMD_RELOAD_REQUIRED=1
        if [ "$SERVICE_NAME" = "node-exporter.service" ]; then
            NODE_EXPORTER_UNIT_CHANGED=1
        elif [ "$SERVICE_NAME" = "cadvisor.service" ]; then
            CADVISOR_UNIT_CHANGED=1
        else
            BLACKBOX_UNIT_CHANGED=1
        fi
    fi
}

echo "==> Проверка systemd unit-файлов..."
install_service_file "$SERVICE_FILE" "node-exporter.service"
install_service_file "$CADVISOR_SERVICE_FILE" "cadvisor.service"
install_service_file "$BLACKBOX_SERVICE_FILE" "blackbox-exporter.service"

if [ "$SYSTEMD_RELOAD_REQUIRED" -eq 1 ]; then
    echo "==> Обнаружены изменения unit-файлов; перезагружаем конфигурацию systemd..."
    systemctl daemon-reload
else
    echo "==> Unit-файлы не изменились; daemon-reload не требуется."
fi

echo "==> Проверка и запуск сервисов..."
NODE_EXPORTER_WAS_ACTIVE=0
if systemctl is-active --quiet node-exporter; then
    echo "==> node-exporter уже запущен."
    NODE_EXPORTER_WAS_ACTIVE=1
else
    echo "==> node-exporter не запущен."
fi
systemctl enable --now node-exporter
if [ "$NODE_EXPORTER_UNIT_CHANGED" -eq 1 ] && [ "$NODE_EXPORTER_WAS_ACTIVE" -eq 1 ]; then
    echo "==> Unit-файл node-exporter изменён; перезапускаем сервис для применения изменений."
    systemctl restart node-exporter
fi

CADVISOR_WAS_ACTIVE=0
if systemctl is-active --quiet cadvisor; then
    echo "==> cadvisor уже запущен."
    CADVISOR_WAS_ACTIVE=1
else
    echo "==> cadvisor не запущен."
fi
systemctl enable --now cadvisor
if [ "$CADVISOR_UNIT_CHANGED" -eq 1 ] && [ "$CADVISOR_WAS_ACTIVE" -eq 1 ]; then
    echo "==> Unit-файл cadvisor изменён; перезапускаем сервис для применения изменений."
    systemctl restart cadvisor
fi

BLACKBOX_WAS_ACTIVE=0
if systemctl is-active --quiet blackbox-exporter; then
    echo "==> blackbox-exporter уже запущен."
    BLACKBOX_WAS_ACTIVE=1
else
    echo "==> blackbox-exporter не запущен."
fi
systemctl enable --now blackbox-exporter
if [ "$BLACKBOX_UNIT_CHANGED" -eq 1 ] && [ "$BLACKBOX_WAS_ACTIVE" -eq 1 ]; then
    echo "==> Unit-файл blackbox-exporter изменён; перезапускаем сервис для применения изменений."
    systemctl restart blackbox-exporter
fi

echo "==> Статус сервиса node-exporter:"
systemctl status node-exporter --no-pager

echo "==> Статус сервиса cadvisor:"
systemctl status cadvisor --no-pager

echo "==> Статус сервиса blackbox-exporter:"
systemctl status blackbox-exporter --no-pager

echo "==> Готово! Node Exporter версии $LATEST_VERSION, cAdvisor и Blackbox Exporter latest установлены и запущены."