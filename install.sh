#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export LC_ALL=C
die(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
trap 'echo "Installation stopped at line $LINENO. Do not rerun on partial state; inspect or restore VPS snapshot." >&2' ERR
[[ $EUID == 0 ]] || die "Run as root"
source /etc/os-release
[[ $ID == debian && $VERSION_ID == 12 && $(dpkg --print-architecture) == amd64 ]] || die "Debian 12 amd64 required"
[[ -t 0 ]] || die "Interactive terminal required"
for p in prosody coturn jitsi-meet jicofo jitsi-videobridge2; do
  if dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null | grep -Eq 'installed|config-files'; then die "Existing $p detected"; fi
done
[[ ! -e /etc/prosody && ! -e /etc/surik && ! -e /etc/turnserver.conf ]] || die "Existing configuration detected"
read -rp 'Corporate domain: ' DOMAIN
[[ $DOMAIN =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ && ${#DOMAIN} -le 240 ]] || die "Invalid domain"
read -rp 'Public IPv4: ' IP
[[ $IP =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "Invalid IPv4"
IFS=. read -ra octets <<< "$IP"
for n in "${octets[@]}"; do [[ $n == 0 || $n != 0* ]] && ((10#$n <= 255)) || die "Invalid IPv4"; done
ip -4 -o addr show | grep -Fq " $IP/" || die "Public IPv4 must be assigned directly to VPS (NAT unsupported)"
read -rp "Let's Encrypt email: " EMAIL
[[ $EMAIL =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]] || die "Invalid email"
read -rp 'First XMPP administrator username: ' ADMIN
[[ $ADMIN =~ ^[a-z][a-z0-9_-]{0,31}$ ]] || die "Invalid username"
UPLOAD=upload.$DOMAIN
for h in "$DOMAIN" "$UPLOAD"; do
  [[ $(getent ahostsv4 "$h" | awk '{print $1}' | sort -u) == "$IP" ]] || die "DNS A mismatch: $h"
done
for port in 5222 5280 3478 5349; do
  [[ -z $(ss -H -lntu "sport = :$port") ]] || die "Port $port occupied"
done
[[ ! -e /etc/nginx/sites-available/surik.conf && ! -e /etc/nginx/sites-enabled/surik.conf ]] || die "Existing Surik nginx site"
echo "Install Prosody 13, SQL, TURN, TLS, XMPP HTTPS endpoints; add UFW allow rules (do not enable UFW)."
echo "DNS: $DOMAIN, $UPLOAD; MUC: chats.$DOMAIN; admin: $ADMIN@$DOMAIN"
read -rp 'VPS snapshot available and changes approved? Type YES: ' OK
[[ $OK == YES ]] || exit 0
install -d -m 700 /etc/surik
apt-get update
apt-get install -y ca-certificates curl gnupg
curl -fsSL https://prosody.im/files/prosody-debian-packages.key -o /etc/surik/prosody-repo.key
gpg --batch --yes --dearmor -o /usr/share/keyrings/surik-prosody.gpg /etc/surik/prosody-repo.key
gpg --show-keys --fingerprint /usr/share/keyrings/surik-prosody.gpg
read -rp 'Verify displayed key against prosody.im official documentation; type YES: ' OK
[[ $OK == YES ]] || die "Key not approved"
echo 'deb [signed-by=/usr/share/keyrings/surik-prosody.gpg] https://packages.prosody.im/debian bookworm main' >/etc/apt/sources.list.d/surik-prosody.list
apt-get update
VERSION=$(apt-cache policy prosody | awk '/Candidate:/ {print $2}')
[[ $VERSION == 13.* ]] || die "Prosody 13 candidate required"
packages=( "prosody=$VERSION" mariadb-server nginx certbot coturn ufw lua5.4 lua-dbi-mysql lua-sql-mysql openssl luarocks liblua5.4-dev build-essential )
apt-get -s install --no-upgrade "${packages[@]}"
read -rp 'Approve package transaction above? Type YES: ' OK
[[ $OK == YES ]] || die "Package transaction declined"
apt-get install -y --no-upgrade "${packages[@]}"
systemctl stop prosody coturn
systemctl enable --now mariadb nginx
[[ -z $(ss -H -lnt 'sport = :3306' | awk '$4 !~ /^127\.0\.0\.1:3306$/ && $4 !~ /^\[::1\]:3306$/') ]] || die "MariaDB exposed"
[[ $(mariadb -Nse "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='surik_xmpp'") == 0 ]] || die "Database exists"
[[ $(mariadb -Nse "SELECT COUNT(*) FROM mysql.user WHERE User='surik_xmpp'") == 0 ]] || die "SQL user exists"
DBPASS=$(openssl rand -hex 32)
TURN=$(openssl rand -hex 32)
mariadb <<SQL
CREATE DATABASE surik_xmpp CHARACTER SET utf8mb4;
CREATE USER 'surik_xmpp'@'localhost' IDENTIFIED BY '$DBPASS';
GRANT ALL PRIVILEGES ON surik_xmpp.* TO 'surik_xmpp'@'localhost';
SQL
install -d -o prosody -g prosody /var/lib/prosody/custom_plugins
luarocks --lua-version=5.4 --tree=/var/lib/prosody/custom_plugins install mod_sasl2 37-1
luarocks --lua-version=5.4 --tree=/var/lib/prosody/custom_plugins install mod_sasl_ssdp 9-1
chmod -R a+rX /var/lib/prosody/custom_plugins
install -d -m 755 /var/www/surik-acme
cat >/etc/nginx/sites-available/surik.conf <<NGINX
server {
 listen 80;
 server_name $DOMAIN $UPLOAD;
 location /.well-known/acme-challenge/ { root /var/www/surik-acme; }
 location / { return 404; }
}
NGINX
chmod 644 /etc/nginx/sites-available/surik.conf
ln -s /etc/nginx/sites-available/surik.conf /etc/nginx/sites-enabled/surik.conf
nginx -t
systemctl reload nginx
for p in 80/tcp 443/tcp 5222/tcp 3478/tcp 3478/udp 5349/tcp 49152:49252/udp; do ufw allow "$p"; done
certbot certonly --webroot -w /var/www/surik-acme --non-interactive --agree-tos -m "$EMAIL" --cert-name "$DOMAIN" -d "$DOMAIN" -d "$UPLOAD"
install -d -m 750 -o root -g prosody /etc/prosody/certs
install -d -m 750 -o root -g turnserver /etc/coturn/certs
cat >/etc/letsencrypt/renewal-hooks/deploy/50-surik <<HOOK
#!/bin/bash
set -euo pipefail
[[ "\$RENEWED_LINEAGE" == "/etc/letsencrypt/live/$DOMAIN" ]] || exit 0
for service in prosody coturn; do
 group=prosody
 [[ "\$service" != coturn ]] || group=turnserver
 install -m 640 -o root -g "\$group" "\$RENEWED_LINEAGE/fullchain.pem" "/etc/\$service/certs/$DOMAIN.crt"
 install -m 640 -o root -g "\$group" "\$RENEWED_LINEAGE/privkey.pem" "/etc/\$service/certs/$DOMAIN.key"
done
if systemctl is-active --quiet prosody; then systemctl reload prosody; fi
if systemctl is-active --quiet coturn; then systemctl restart coturn; fi
HOOK
chmod 750 /etc/letsencrypt/renewal-hooks/deploy/50-surik
RENEWED_LINEAGE=/etc/letsencrypt/live/$DOMAIN /etc/letsencrypt/renewal-hooks/deploy/50-surik
cp -a /etc/prosody/prosody.cfg.lua /etc/surik/prosody.original
cp -a /etc/turnserver.conf /etc/surik/turnserver.original
cat >/etc/prosody/prosody.cfg.lua <<LUA
admins = { "$ADMIN@$DOMAIN" }
data_path = "/var/lib/prosody"
plugin_paths = { "/var/lib/prosody/custom_plugins/share/lua/5.4" }
allow_registration = false
authentication = "internal_hashed"
password_hash = "SHA-256"
c2s_require_encryption = true
modules_disabled = { "s2s" }
modules_enabled = {
 "roster"; "saslauth"; "sasl2"; "sasl_ssdp"; "tls"; "disco"; "ping";
 "vcard_legacy"; "pep"; "private"; "blocklist"; "bookmarks";
 "mam"; "carbons"; "offline"; "smacks"; "csi"; "csi_simple";
 "cloud_notify"; "websocket"; "bosh"; "turn_external"; "admin_shell";
}
storage = "sql"
sql = { driver="MySQL"; database="surik_xmpp"; username="surik_xmpp"; password="$DBPASS"; host="localhost" }
sql_manage_tables = true
http_ports = {5280}
http_interfaces = {"127.0.0.1"}
https_ports = {}
trusted_proxies = {"127.0.0.1"}
consider_bosh_secure = true
consider_websocket_secure = true
default_archive_policy = true
archive_expires_after = "1y"
max_archive_query_results = 50
turn_external_host = "$DOMAIN"
turn_external_port = 3478
turn_external_tcp = true
turn_external_tls_port = 5349
turn_external_secret = "$TURN"
turn_external_ttl = 86400
VirtualHost "$DOMAIN"
 ssl = { certificate="/etc/prosody/certs/$DOMAIN.crt"; key="/etc/prosody/certs/$DOMAIN.key" }
 http_host = "$DOMAIN"
 http_external_url = "https://$DOMAIN/"
 disable_sasl_mechanisms = { "PLAIN"; "OAUTHBEARER"; "DIGEST-MD5" }
Component "chats.$DOMAIN" "muc"
 modules_enabled = { "muc_mam" }
 restrict_room_creation = "local"
 muc_room_default_public = false
 muc_room_default_public_jids = false
 muc_room_default_members_only = true
 muc_room_default_persistent = true
 muc_room_allow_persistent = true
 muc_room_allow_public = false
 muc_room_default_history_length = 0
 muc_log_by_default = true
 log_all_rooms = true
 muc_log_presences = false
 muc_log_expires_after = "1y"
 muc_mam_allow_unjoined_queries = false
Component "$UPLOAD" "http_file_share"
 http_external_url = "https://$UPLOAD/"
 http_file_share_size_limit = 100 * 1024 * 1024
 http_file_share_daily_quota = 1024 * 1024 * 1024
 http_file_share_global_quota = 50 * 1024 * 1024 * 1024
 http_file_share_expires_after = "1y"
LUA
chown root:prosody /etc/prosody/prosody.cfg.lua
chmod 640 /etc/prosody/prosody.cfg.lua
cat >/etc/turnserver.conf <<TURNCONF
listening-ip=$IP
relay-ip=$IP
listening-port=3478
tls-listening-port=5349
min-port=49152
max-port=49252
realm=$DOMAIN
server-name=$DOMAIN
fingerprint
use-auth-secret
static-auth-secret=$TURN
cert=/etc/coturn/certs/$DOMAIN.crt
pkey=/etc/coturn/certs/$DOMAIN.key
no-tlsv1
no-tlsv1_1
no-dtls
no-tcp-relay
no-cli
no-multicast-peers
no-loopback-peers
user-quota=12
total-quota=80
denied-peer-ip=0.0.0.0-0.255.255.255
denied-peer-ip=10.0.0.0-10.255.255.255
denied-peer-ip=100.64.0.0-100.127.255.255
denied-peer-ip=127.0.0.0-127.255.255.255
denied-peer-ip=169.254.0.0-169.254.255.255
denied-peer-ip=172.16.0.0-172.31.255.255
denied-peer-ip=192.168.0.0-192.168.255.255
denied-peer-ip=224.0.0.0-255.255.255.255
TURNCONF
chown root:turnserver /etc/turnserver.conf
chmod 640 /etc/turnserver.conf
install -d /etc/systemd/system/{prosody,coturn}.service.d
printf '[Unit]\nRequires=mariadb.service\nAfter=mariadb.service\n[Service]\nRestart=on-failure\nRestartSec=5s\n' >/etc/systemd/system/prosody.service.d/surik.conf
printf '[Unit]\nWants=network-online.target\nAfter=network-online.target\n[Service]\nRestart=on-failure\nRestartSec=5s\n' >/etc/systemd/system/coturn.service.d/surik.conf
cat >>/etc/nginx/sites-available/surik.conf <<NGINX
server {
 listen 443 ssl;
 server_name $DOMAIN;
 ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
 ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
 ssl_protocols TLSv1.2 TLSv1.3;
 location / { return 404; }
 location = /xmpp-websocket {
  proxy_pass http://127.0.0.1:5280;
  proxy_http_version 1.1;
  proxy_set_header Host \$host;
  proxy_set_header Upgrade \$http_upgrade;
  proxy_set_header Connection "upgrade";
  proxy_read_timeout 900s;
 }
 location = /http-bind {
  proxy_pass http://127.0.0.1:5280;
  proxy_set_header Host \$host;
  proxy_read_timeout 120s;
 }
}
server {
 listen 443 ssl;
 server_name $UPLOAD;
 ssl_certificate /etc/letsencrypt/live/$DOMAIN/fullchain.pem;
 ssl_certificate_key /etc/letsencrypt/live/$DOMAIN/privkey.pem;
 ssl_protocols TLSv1.2 TLSv1.3;
 client_max_body_size 100m;
 location /file_share {
  proxy_pass http://127.0.0.1:5280;
  proxy_set_header Host \$host;
  proxy_request_buffering off;
 }
 location / { return 404; }
}
NGINX
prosodyctl check config
nginx -t
systemctl daemon-reload
systemctl enable --now prosody coturn certbot.timer
systemctl reload nginx
prosodyctl adduser "$ADMIN@$DOMAIN"
for s in prosody coturn nginx mariadb; do systemctl is-active --quiet "$s"; done
prosodyctl check config
dpkg-query -W prosody mariadb-server nginx coturn certbot > /etc/surik/packages.txt
apt-cache policy prosody mariadb-server nginx coturn certbot >> /etc/surik/packages.txt
echo "Services active. Test Monal/Conversations, MAM, MUC, upload, calls and push before acceptance."
echo "Account: $ADMIN@$DOMAIN"
