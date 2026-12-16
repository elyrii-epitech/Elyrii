#!/usr/bin/env bash
# Run with sudo on the Elyrii VPS: bash configure-auth-https.sh <public-IP-or-domain>
set -euo pipefail
if [[ "${EUID}" -ne 0 || "$#" -ne 1 ]]; then
    echo 'Usage: sudo bash configure-auth-https.sh <public-IP-or-domain>' >&2
    exit 64
fi
auth_host="$1"
if [[ ! "$auth_host" =~ ^[a-zA-Z0-9.-]+$ ]]; then
    echo 'Use a public IPv4 address or DNS hostname.' >&2
    exit 64
fi
auth_state=/var/lib/elyrii-https
auth_certbot=certbot/certbot:v5.4.0
auth_network="$(docker inspect server --format '{{range $name, $value := .NetworkSettings.Networks}}{{$name}}{{end}}')"
mkdir -p "$auth_state/webroot" "$auth_state/letsencrypt"
chmod 700 "$auth_state" "$auth_state/letsencrypt"
chmod 755 "$auth_state/webroot"
if docker inspect elyrii-https >/dev/null 2>&1; then
    if [[ "$(docker inspect elyrii-https --format '{{index .Config.Labels "elyrii.auth-https"}}')" != true ]]; then
        echo 'Existing HTTPS container is not managed by this script.' >&2
        exit 1
    fi
else
    if [[ ! -f "$auth_state/nginx.conf" ]]; then
        cat > "$auth_state/nginx.conf" <<'NGINX'
server {
    listen 80;
    server_name _;
    location /.well-known/acme-challenge/ { root /var/www/certbot; }
    location / { return 503; }
}
NGINX
    fi
    docker run -d --name elyrii-https --label elyrii.auth-https=true \
        --restart unless-stopped --network "$auth_network" -p 80:80 -p 443:443 \
        -v "$auth_state/nginx.conf:/etc/nginx/conf.d/default.conf:ro" \
        -v "$auth_state/webroot:/var/www/certbot:ro" \
        -v "$auth_state/letsencrypt:/etc/letsencrypt:ro" nginx:stable-alpine >/dev/null
fi
docker start elyrii-https >/dev/null
auth_identifier=(--domain "$auth_host")
auth_profile=()
if python3 -c 'import ipaddress,sys;ipaddress.ip_address(sys.argv[1])' "$auth_host" 2>/dev/null; then
    auth_identifier=(--ip-address "$auth_host")
    auth_profile=(--preferred-profile shortlived)
fi
docker run --rm \
    -v "$auth_state/letsencrypt:/etc/letsencrypt" \
    -v "$auth_state/webroot:/var/www/certbot" "$auth_certbot" certonly \
    --webroot --webroot-path /var/www/certbot --cert-name elyrii-api \
    --non-interactive --agree-tos --register-unsafely-without-email \
    --keep-until-expiring "${auth_identifier[@]}" "${auth_profile[@]}"
cat > "$auth_state/nginx.conf" <<NGINX
map \$http_upgrade \$elyrii_connection { default upgrade; '' close; }
server {
    listen 80;
    server_name $auth_host;
    location /.well-known/acme-challenge/ { root /var/www/certbot; }
    location / { return 308 https://$auth_host\$request_uri; }
}
server {
    listen 443 ssl;
    server_name $auth_host;
    ssl_certificate /etc/letsencrypt/live/elyrii-api/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/elyrii-api/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    client_max_body_size 20m;
    location / {
        resolver 127.0.0.11 valid=10s ipv6=off;
        set \$elyrii_upstream server:3000;
        proxy_pass http://\$elyrii_upstream;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$elyrii_connection;
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
    }
}
NGINX
docker exec elyrii-https nginx -t
docker exec elyrii-https nginx -s reload
cat > "$auth_state/renew.sh" <<'RENEW'
#!/usr/bin/env bash
set -euo pipefail
docker run --rm -v /var/lib/elyrii-https/letsencrypt:/etc/letsencrypt \
    -v /var/lib/elyrii-https/webroot:/var/www/certbot certbot/certbot:v5.4.0 \
    renew --cert-name elyrii-api --quiet --no-random-sleep-on-renew
docker exec elyrii-https nginx -t
docker exec elyrii-https nginx -s reload
RENEW
chmod 700 "$auth_state/renew.sh"
cat > /etc/systemd/system/elyrii-https-renew.service <<'SERVICE'
[Unit]
Description=Renew Elyrii HTTPS certificate and reload nginx
After=docker.service
Requires=docker.service
[Service]
Type=oneshot
ExecStart=/var/lib/elyrii-https/renew.sh
SERVICE
cat > /etc/systemd/system/elyrii-https-renew.timer <<'TIMER'
[Unit]
Description=Check Elyrii HTTPS certificate twice daily
[Timer]
OnCalendar=*-*-* 00,12:00:00
RandomizedDelaySec=600
Persistent=true
[Install]
WantedBy=timers.target
TIMER
systemctl daemon-reload
systemctl enable --now elyrii-https-renew.timer >/dev/null
echo "HTTPS configured for $auth_host with automatic certificate renewal."
