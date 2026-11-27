#!/bin/bash
set -e

export DEBIAN_FRONTEND=noninteractive

# Základní nástroje (uuidgen, wget, python3 pro API skript, locales pro frontend)
sudo apt-get update
sudo apt-get install -y wget ca-certificates uuid-runtime openssl python3 locales
sudo sed -i -E 's/^# *(en_US\.UTF-8 UTF-8)/\1/; s/^# *(cs_CZ\.UTF-8 UTF-8)/\1/' /etc/locale.gen
sudo locale-gen

# Oficiální repozitář Zabbix 8.0 pro Debian 13
wget -q -O /tmp/zabbix-release.deb https://repo.zabbix.com/zabbix/8.0/release/debian/pool/main/z/zabbix-release/zabbix-release_latest_8.0+debian13_all.deb
sudo dpkg -i /tmp/zabbix-release.deb
sudo apt-get update

# Zabbix server, frontend, Apache, MariaDB a Agent 2
sudo apt-get install -y mariadb-server zabbix-server-mysql zabbix-frontend-php \
    zabbix-apache-conf zabbix-sql-scripts zabbix-agent2

sudo systemctl enable mariadb
sudo systemctl start mariadb

# Heslo databáze se generuje až ve VM (v Gitu žádná hesla nejsou)
SECRET_DIR="/var/lib/zabbix-install"
sudo install -d -m 700 $SECRET_DIR
if [ ! -s $SECRET_DIR/db-password ]; then
    openssl rand -hex 24 | sudo tee $SECRET_DIR/db-password > /dev/null
    sudo chmod 600 $SECRET_DIR/db-password
fi
DB_PASSWORD=$(sudo cat $SECRET_DIR/db-password)

# Databáze a uživatel zabbix
sudo mariadb -uroot <<SQL
CREATE DATABASE IF NOT EXISTS zabbix CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE USER IF NOT EXISTS 'zabbix'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER 'zabbix'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON zabbix.* TO 'zabbix'@'localhost';
CREATE USER IF NOT EXISTS 'zabbix'@'127.0.0.1' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER 'zabbix'@'127.0.0.1' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON zabbix.* TO 'zabbix'@'127.0.0.1';
FLUSH PRIVILEGES;
SQL

# Import schématu jen při prvním spuštění
if ! sudo mariadb -uroot -N -e "SELECT 1 FROM information_schema.tables WHERE table_schema='zabbix' AND table_name='dbversion'" | grep -q 1; then
    sudo mariadb -uroot -e "SET GLOBAL log_bin_trust_function_creators = 1;"
    zcat /usr/share/zabbix/sql-scripts/mysql/server.sql.gz | sudo mariadb --default-character-set=utf8mb4 -uroot zabbix
    sudo mariadb -uroot -e "SET GLOBAL log_bin_trust_function_creators = 0;"
fi
