# Zabbix 8.0 LTS na Debianu 13

![Debian 13 server s monitoringem Zabbix](Images/debian-zabbix8-hero.png)

Reprodukovatelná školní instalace Zabbix serveru 8.0 LTS, MariaDB, webového rozhraní přes Apache 2.4 a **Zabbix Agent 2** na boxu `bento/debian-13`. Autor: **Daniel Kozak**. Web běží na **http://127.0.0.1:8080/** (přesměruje na `/zabbix/`). VM má 2 CPU a 2 GB RAM, hostname `debian13`, SSH na 127.0.0.1:2206; na rozdíl od FreeBSD varianty se nic nekompiluje, vše jde z oficiálních balíčků.

| Co | Hodnota |
| --- | --- |
| Web Zabbixu | **http://127.0.0.1:8080/** (jen z hostitele, `127.0.0.1`) |
| SSH | `vagrant ssh` (vlastní přesměrování `127.0.0.1:2206`) |
| Přihlášení | uživatel `Admin`, heslo viz [Hesla](#hesla) |
| Název serveru v záhlaví | Daniel Kozak · Debian 13 · Zabbix 8 |

## Spuštění

Požadavky: Vagrant, VirtualBox, internet. V kořeni projektu:

```sh
vagrant validate
vagrant up
vagrant ssh
```

Provisioning běží automaticky; zopakovat ho lze `vagrant provision` (existující databáze se znovu neimportuje, název hosta ani heslo se nemění). Pomocné skripty a export se do VM nahrají `file` provisionerem, takže se nepoužívá sdílená složka `/vagrant`. Skript končí při chybě nenulovým kódem.

## Co instalace dělá (`scripts/install.sh` a `scripts/configure.sh`)

1. Přidá **oficiální repozitář Zabbix 8.0 pro Debian 13** (`zabbix-release_latest_8.0+debian13_all.deb`).
2. Nainstaluje `zabbix-server-mysql`, `zabbix-frontend-php`, `zabbix-apache-conf`, `zabbix-sql-scripts`, `zabbix-agent2` a `mariadb-server`.
3. Vytvoří databázi `zabbix` (`utf8mb4`, `utf8mb4_bin`) a účet omezený na ni; heslo se generuje ve VM do `/var/lib/zabbix-install/db-password` (pouze root). V Gitu nejsou žádná hesla. Import schématu proběhne jen poprvé.
4. Nastaví server (`/etc/zabbix/zabbix_server.conf`) a frontend (`/etc/zabbix/web/zabbix.conf.php`) – PHP wizard se neprochází. Titulek webu: **Daniel Kozak · Debian 13 · Zabbix 8**.
5. Nastaví Agent 2: `Server=127.0.0.1`, `ServerActive=127.0.0.1`, `HostMetadata=SPOS`, `Timeout=30` a **unikátní `Hostname`** ve tvaru `debian13-kozak-dan-<první část UUID>` (např. `debian13-kozak-dan-f1591321`). UUID se vygeneruje jednou (`/var/lib/zabbix-install/zabbix-hostname`), takže název zůstává stejný po restartu VM i po opakovaném provisioningu.
6. Přes Zabbix API (`scripts/configure-hosts.py`) založí skupinu `SPOS Lab`, hosta s unikátním názvem (šablona `Linux by Zabbix agent`) a host `sposdk.cz` (import `Zabbix/export/sposdk.cz_hosts.yaml`). Heslo uživatele `Admin` přenastaví na náhodné.

## Hesla

V repozitáři, README ani na snímcích obrazovky žádná hesla nejsou. Vznikají až uvnitř VM při prvním provisioningu a uchovávají se v `/var/lib/zabbix-install/` (adresář `0700`, soubory `0600`, pouze root):

- `db-password` – heslo databázového uživatele `zabbix` (`openssl rand -hex 24`); skript ho zapíše do `zabbix_server.conf` a `zabbix.conf.php`,
- `admin-password` – náhodné heslo uživatele `Admin`, které skript nastaví přes API místo výchozího.

Heslo pro přihlášení zobrazíte ve VM:

```sh
sudo cat /var/lib/zabbix-install/admin-password
```

Přihlaste se na http://127.0.0.1:8080/ jako `Admin`. Název hosta zjistíte: `cat /var/lib/zabbix-install/zabbix-hostname` (musí odpovídat hostu v **Data collection → Hosts**).

## Monitoring certifikátu `sposdk.cz` a úprava exportu

Host `sposdk.cz` se importuje z `Zabbix/export/sposdk.cz_hosts.yaml` do skupiny `Web Certificate`. Původní export byl pro Zabbix 7.0, proto jsem ho pro 8.0 upravil takto:

- `version: '7.0'` změněno na `version: '8.0'`,
- rozhraní hosta je uvedeno explicitně (`type: ZABBIX`, `ip: 127.0.0.1`, `port: '10050'`) místo samotného `interface_ref`, protože kontrolu provádí místní Agent 2,
- nepovinné položky `inventory_mode` a `description` u makra byly vynechány.

Hodnotu certifikátu sbírá položka **TLS certificate: days until expiry** (`sposdk.cert.days`): Agent 2 spouští `scripts/sposdk-cert-days.sh`, který přes `openssl` spočítá dny do konce platnosti certifikátu `https://sposdk.cz`. Skript `configure-hosts.py` ji hostu doplní, pokud po importu žádnou položku pro certifikát nemá.

## Ověření

```sh
vagrant ssh
systemctl is-active mariadb zabbix-server zabbix-agent2 apache2
sudo systemctl status mariadb zabbix-server zabbix-agent2 apache2 --no-pager
zabbix_server -V
zabbix_agent2 -V
cat /var/lib/zabbix-install/zabbix-hostname
sudo journalctl -u zabbix-agent2 --no-pager | tail
```

Ve webu otevřete **Monitoring → Latest data** a vyberte hosta s unikátním názvem a `sposdk.cz`. První data přijdou za pár minut.

## Snímky obrazovky

### Web s názvem serveru

![Úvodní přehled Zabbixu](Images/Image-01.png)

Úvodní přehled Zabbixu 8.0.0 běží na `http://127.0.0.1:8080/` a v záhlaví má název serveru Daniel Kozak · Debian 13 · Zabbix 8.

### Místní host

![Seznam hostů](Images/Image-02.png)

Seznam hostů ukazuje místní Debian `debian13-kozak-dan-f1591321`, host `sposdk.cz` a výchozí Zabbix server, všechny dostupné přes agenta.

### Aktuální data místního hosta

![Latest data místního hosta](Images/Image-03.png)

V Latest data má místní host aktuální hodnoty z Agenta 2, například volnou paměť nebo přepínání kontextu.

### Monitoring certifikátu `sposdk.cz`

![Latest data hosta sposdk.cz](Images/Image-04.png)

V Latest data hosta `sposdk.cz` je vidět, že TLS certifikát vyprší za 159 dní.

### Běh služeb

![Výstup systemctl status](Images/Image-05.png)

Výpis `systemctl status` ukazuje běžící a povolené služby Zabbix Agent 2 a Apache a úspěšný start Zabbix serveru.

## Řešení potíží

- Chyba při `apt-get`/`wget`: ověřte síť a DNS ve VM, pak `vagrant provision`.
- Web není dostupný: `sudo systemctl status apache2 php*-fpm`, `sudo apache2ctl configtest`.
- Server neběží: `sudo tail /var/log/zabbix/zabbix_server.log`.
- Agent: `sudo journalctl -u zabbix-agent2`, konfigurace `/etc/zabbix/zabbix_agent2.conf`.
- `sposdk.cz` bez dat: ověřte přístup VM na `sposdk.cz:443` a `/usr/local/libexec/zabbix/sposdk-cert-days.sh`.
- Apache při startu vypíše upozornění `AH00558` o chybějícím `ServerName`; je to jen varování a web funguje.

## Zdroje

- [Zabbix 8.0 – instalace z balíčků](https://www.zabbix.com/documentation/8.0/en/manual/installation/install/packages)
- [Zabbix 8.0 – monitorování certifikátů agentem 2](https://www.zabbix.com/documentation/8.0/en/manual/guides/monitor_certificate)
- [Oficiální stránka ke stažení Zabbixu](https://www.zabbix.com/download)
