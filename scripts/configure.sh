#!/bin/bash
set -e

SECRET_DIR="/var/lib/zabbix-install"
DB_PASSWORD=$(sudo cat $SECRET_DIR/db-password)

# Unikátní hostname (po prvním vygenerování zůstává stejný i po restartu a opakovaném provisioningu)
UNIQUE_HOSTNAME="debian13-kozak-dan-$(uuidgen)"
SHORT_HOSTNAME=$(echo $UNIQUE_HOSTNAME | cut -d'-' -f1,2,3,4)
if [ -s $SECRET_DIR/zabbix-hostname ]; then
    SHORT_HOSTNAME=$(sudo cat $SECRET_DIR/zabbix-hostname)
else
    echo $SHORT_HOSTNAME | sudo tee $SECRET_DIR/zabbix-hostname > /dev/null
fi
echo "Hostname v Zabbixu: $SHORT_HOSTNAME"

# Konfigurace zabbix_server.conf
ZBX_SERVER_CONF="/etc/zabbix/zabbix_server.conf"
[ -f $ZBX_SERVER_CONF-orig ] || sudo cp -v $ZBX_SERVER_CONF $ZBX_SERVER_CONF-orig
sudo sed -i -E '/^[[:space:]]*(DBHost|DBName|DBUser|DBPassword|Timeout)=/d' $ZBX_SERVER_CONF
sudo tee -a $ZBX_SERVER_CONF > /dev/null <<CONF
DBHost=127.0.0.1
DBName=zabbix
DBUser=zabbix
DBPassword=${DB_PASSWORD}
Timeout=15
CONF
sudo chown root:zabbix $ZBX_SERVER_CONF
sudo chmod 640 $ZBX_SERVER_CONF

# Konfigurace zabbix_agent2.conf
ZBX_AGENT_CONF="/etc/zabbix/zabbix_agent2.conf"
[ -f $ZBX_AGENT_CONF-orig ] || sudo cp -v $ZBX_AGENT_CONF $ZBX_AGENT_CONF-orig
sudo sed -i -E '/^[[:space:]]*(Server|ServerActive|Hostname|HostnameItem|HostMetadata|Timeout)=/d' $ZBX_AGENT_CONF
sudo tee -a $ZBX_AGENT_CONF > /dev/null <<CONF
Server=127.0.0.1
ServerActive=127.0.0.1
Hostname=$SHORT_HOSTNAME
HostMetadata=SPOS
Timeout=30
CONF
sudo diff -u $ZBX_AGENT_CONF-orig $ZBX_AGENT_CONF || true

# Záložní kontrola certifikátu (UserParameter)
sudo install -d -m 755 /usr/local/libexec/zabbix
sudo install -m 755 /tmp/sposdk-cert-days.sh /usr/local/libexec/zabbix/sposdk-cert-days.sh
echo 'UserParameter=sposdk.cert.days,/usr/local/libexec/zabbix/sposdk-cert-days.sh' | sudo tee /etc/zabbix/zabbix_agent2.d/sposdk.conf > /dev/null

# PHP časová zóna (php-fpm i mod_php varianta balíčku)
[ -f /etc/zabbix/php-fpm.conf ] && sudo sed -i -E 's|^[; ]*php_value\[date\.timezone\].*|php_value[date.timezone] = Europe/Prague|' /etc/zabbix/php-fpm.conf
sudo sed -i -E 's|^[# ]*php_value date\.timezone.*|        php_value date.timezone Europe/Prague|' /etc/zabbix/apache.conf || true

# Frontend: konfigurace bez webového průvodce
PHP_USER=$(awk -F'[ =]+' '/^user[ ]*=/ {print $2; exit}' /etc/zabbix/php-fpm.conf 2>/dev/null || true)
PHP_USER=${PHP_USER:-www-data}
sudo install -d -m 755 /etc/zabbix/web
sudo tee /etc/zabbix/web/zabbix.conf.php > /dev/null <<CONF
<?php
\$DB['TYPE'] = 'MYSQL';
\$DB['SERVER'] = '127.0.0.1';
\$DB['PORT'] = '3306';
\$DB['DATABASE'] = 'zabbix';
\$DB['USER'] = 'zabbix';
\$DB['PASSWORD'] = '${DB_PASSWORD}';
\$DB['SCHEMA'] = '';
\$DB['ENCRYPTION'] = false;
\$DB['KEY_FILE'] = '';
\$DB['CERT_FILE'] = '';
\$DB['CA_FILE'] = '';
\$DB['VERIFY_HOST'] = false;
\$DB['CIPHER_LIST'] = '';
\$DB['VAULT'] = '';
\$DB['DOUBLE_IEEE754'] = true;
\$ZBX_SERVER = '127.0.0.1';
\$ZBX_SERVER_PORT = '10051';
\$ZBX_SERVER_NAME = 'Daniel Kozak · Debian 13 · Zabbix 8';
\$IMAGE_FORMAT_DEFAULT = IMAGE_FORMAT_PNG;
CONF
sudo chown $PHP_USER:$PHP_USER /etc/zabbix/web/zabbix.conf.php
sudo chmod 600 /etc/zabbix/web/zabbix.conf.php

# Apache: přesměrování / na /zabbix/
echo 'RedirectMatch ^/$ /zabbix/' | sudo tee /etc/apache2/conf-available/zabbix-root.conf > /dev/null
sudo a2enmod proxy_fcgi setenvif rewrite alias
sudo a2enconf zabbix zabbix-root
sudo apache2ctl configtest

# Restart služeb
PHPFPM_UNIT=$(systemctl list-unit-files --no-legend 'php*-fpm.service' | awk '{print $1}' | head -n1 || true)
[ -n "$PHPFPM_UNIT" ] && sudo systemctl enable $PHPFPM_UNIT && sudo systemctl restart $PHPFPM_UNIT
sudo systemctl enable zabbix-server zabbix-agent2 apache2
sudo systemctl restart zabbix-server zabbix-agent2 apache2

# Založení hostů přes Zabbix API
sudo python3 -I /tmp/configure-hosts.py "$SHORT_HOSTNAME"

echo "Hotovo: http://127.0.0.1:8080/ (heslo Admin: sudo cat $SECRET_DIR/admin-password)"
