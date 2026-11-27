#!/bin/bash
# Počet dnů do konce platnosti TLS certifikátu https://sposdk.cz
# (záloha, když chybí šablona "Website certificate by Zabbix agent 2")
set -e

EXPIRY=$(echo | timeout 10 openssl s_client -connect sposdk.cz:443 -servername sposdk.cz 2>/dev/null | openssl x509 -noout -enddate | cut -d= -f2-)
[ -n "$EXPIRY" ] || exit 1

END=$(date -d "$EXPIRY" '+%s')
NOW=$(date '+%s')
echo $(( (END - NOW) / 86400 ))
