#!/usr/bin/env python3
"""Založí přes Zabbix API skupinu, hosty a přenastaví heslo uživatele Admin."""
import json
import os
import sys
import time
import urllib.request

API_URL = "http://127.0.0.1/zabbix/api_jsonrpc.php"
SECRET_DIR = "/var/lib/zabbix-install"
ADMIN_FILE = os.path.join(SECRET_DIR, "admin-password")
YAML_FILE = "/tmp/sposdk.cz_hosts.yaml"
LOCAL_TEMPLATES = ["Linux by Zabbix agent", "Linux by Zabbix agent active"]
CERT_TEMPLATE = "Website certificate by Zabbix agent 2"

host_name = sys.argv[1] if len(sys.argv) > 1 else "spos-zabbix8"
token = None


def api(method, params):
    body = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1}).encode()
    headers = {"Content-Type": "application/json-rpc"}
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(API_URL, data=body, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = json.load(resp)
    if "error" in data:
        raise RuntimeError("API %s: %s" % (method, json.dumps(data["error"])))
    return data["result"]


password = "zabbix"
if os.path.isfile(ADMIN_FILE):
    password = open(ADMIN_FILE).read().strip()

last = None
for _ in range(40):
    try:
        token = api("user.login", {"username": "Admin", "password": password})
        break
    except Exception as exc:  # server / web ještě nenaběhl
        last = exc
        time.sleep(3)
if token is None:
    raise last or RuntimeError("Zabbix API není dostupné")

groups = api("hostgroup.get", {"filter": {"name": ["SPOS Lab"]}, "output": ["groupid"]})
group_id = groups[0]["groupid"] if groups else api("hostgroup.create", {"name": "SPOS Lab"})["groupids"][0]

template_id = None
for name in LOCAL_TEMPLATES:
    found = api("template.get", {"filter": {"host": [name]}, "output": ["templateid"]})
    if found:
        template_id = found[0]["templateid"]
        break
if template_id is None:
    raise RuntimeError("Chybí šablona " + " / ".join(LOCAL_TEMPLATES))

# 1) Hlavní host s lokálním Agentem 2 (unikátní název, stejný po každém provisioningu)
if not api("host.get", {"filter": {"host": [host_name]}, "output": ["hostid"]}):
    api("host.create", {
        "host": host_name,
        "name": host_name,
        "groups": [{"groupid": group_id}],
        "templates": [{"templateid": template_id}],
        "interfaces": [{"type": 1, "main": 1, "useip": 1, "ip": "127.0.0.1", "dns": "", "port": "10050"}],
    })

# 2) Host sposdk.cz – kontrola TLS certifikátu
if not api("host.get", {"filter": {"host": ["sposdk.cz"]}, "output": ["hostid"]}):
    cert_tpl = api("template.get", {"filter": {"host": [CERT_TEMPLATE]}, "output": ["templateid"]})
    if cert_tpl:
        with open(YAML_FILE) as fh:
            source = fh.read()
        api("configuration.import", {
            "format": "yaml",
            "source": source,
            "rules": {
                "host_groups": {"createMissing": True, "updateExisting": False},
                "hosts": {"createMissing": True, "updateExisting": False},
            },
        })
    else:
        # Záloha: šablona není dostupná -> vlastní položka přes UserParameter
        api("host.create", {
            "host": "sposdk.cz", "name": "sposdk.cz",
            "groups": [{"groupid": group_id}],
            "interfaces": [{"type": 1, "main": 1, "useip": 1, "ip": "127.0.0.1", "dns": "", "port": "10050"}],
        })

cert_host = api("host.get", {"filter": {"host": ["sposdk.cz"]}, "output": ["hostid"]})[0]["hostid"]
if not api("item.get", {"hostids": [cert_host], "search": {"key_": "cert"}, "output": ["itemid"]}):
    iface = api("hostinterface.get", {"hostids": [cert_host], "filter": {"type": 1, "main": 1}, "output": ["interfaceid"]})
    if not iface:
        raise RuntimeError("Host sposdk.cz nemá hlavní rozhraní Zabbix agenta")
    api("item.create", {
        "hostid": cert_host, "name": "TLS certificate: days until expiry",
        "key_": "sposdk.cert.days", "type": 0, "value_type": 3,
        "interfaceid": iface[0]["interfaceid"], "delay": "1h", "units": "d",
        "description": "Certifikát https://sposdk.cz",
    })

# 3) Přenastavení hesla Admin na náhodné (jednorázově)
if not os.path.isfile(ADMIN_FILE):
    users = api("user.get", {"filter": {"username": ["Admin"]}, "output": ["userid"]})
    if not users:
        raise RuntimeError("Administrátor Admin nebyl nalezen")
    new_password = os.urandom(24).hex()
    api("user.update", {"userid": users[0]["userid"], "passwd": new_password, "current_passwd": password})
    fd = os.open(ADMIN_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as fh:
        fh.write(new_password + "\n")

print("Hosté %s a sposdk.cz jsou připraveni." % host_name)
