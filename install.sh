#!/bin/bash
set -e # Останавливать выполнение при любой ошибке

# Проверка прав суперпользователя
if [ "$EUID" -ne 0 ]; then
  echo "Пожалуйста, запустите скрипт от имени root (используйте sudo)"
  exit 1
fi

# Переменные
INSTALL_DIR="/usr/local/bin/node_exporter"
SERVICE_FILE="node-exporter.service"
CADVISOR_SERVICE_FILE="cadvisor.service"
TEMP_TAR="node_exp.tar.gz"

echo "==> Получение ссылки на последнюю версию node_exporter..."
NODE_EXP_LINK=$(
    curl -s https://api.github.com/repos/prometheus/node_exporter/releases/latest | \
    grep "browser_download_url.*linux-amd64.tar.gz" | \
    cut -d '"' -f 4
)

if [ -z "$NODE_EXP_LINK" ]; then
    echo "Ошибка: Не удалось получить ссылку на скачивание." >&2
    exit 1
fi

echo "Ссылка для скачивания: $NODE_EXP_LINK"

echo "==> Скачивание архива..."
if ! wget -q --show-progress -O "$TEMP_TAR" "$NODE_EXP_LINK"; then
    echo "Ошибка: Не удалось скачать файл $NODE_EXP_LINK." >&2
    exit 1
fi

echo "==> Создание директории $INSTALL_DIR и извлечение файлов..."
mkdir -p "$INSTALL_DIR"
# --strip-components=1 удаляет верхний уровень вложенности (node_exporter-x.x.x.linux-amd64)
# и помещает содержимое (binary, LICENSE, NOTICE) прямо в INSTALL_DIR
tar xzf "$TEMP_TAR" -C "$INSTALL_DIR" --strip-components=1

echo "==> Очистка временных файлов..."
if ! rm -f "$TEMP_TAR"; then
    echo "Ошибка: Не удалось удалить временный файл." >&2
    exit 1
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

echo "==> Установка systemd сервиса..."
if [ -f "$SERVICE_FILE" ]; then
    cp "$SERVICE_FILE" /etc/systemd/system/
    echo "Файл сервиса скопирован в /etc/systemd/system/"
else
    echo "ОШИБКА: Файл $SERVICE_FILE не найден в текущей директории!" >&2
    exit 1
fi

if [ -f "$CADVISOR_SERVICE_FILE" ]; then
    cp "$CADVISOR_SERVICE_FILE" /etc/systemd/system/
    echo "Файл сервиса $CADVISOR_SERVICE_FILE скопирован в /etc/systemd/system/"
else
    echo "ОШИБКА: Файл $CADVISOR_SERVICE_FILE не найден в текущей директории!" >&2
    exit 1
fi

echo "==> Перезагрузка демона systemd и запуск сервиса..."
systemctl daemon-reload
systemctl enable --now node-exporter
systemctl enable --now cadvisor

echo "==> Статус сервиса node-exporter:"
systemctl status node-exporter --no-pager

echo "==> Статус сервиса cadvisor:"
systemctl status cadvisor --no-pager

echo "==> Готово! Node Exporter и cAdvisor успешно установлены и запущены."