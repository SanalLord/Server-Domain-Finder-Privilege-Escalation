#!/bin/bash

echo "====== STRICT DOMAIN DETECTOR ======"
echo ""

domain=""
dc_ip=""

# ==== 1. REALM (EN GÜÇLÜ) ====
realm_out=$(realm list 2>/dev/null)
if [[ ! -z "$realm_out" ]]; then
    domain=$(echo "$realm_out" | grep domain-name | awk '{print $2}')
    echo "[✔] DOMAIN VAR (realm): $domain"
    exit 0
fi

# ==== 2. KERBEROS ====
if [ -f /etc/krb5.conf ]; then
    krb=$(grep -i "default_realm" /etc/krb5.conf | awk '{print $3}')
    if [[ ! -z "$krb" ]]; then
        echo "[✔] DOMAIN VAR (kerberos): $krb"
        exit 0
    fi
fi

# ==== 3. SSSD ====
if [ -f /etc/sssd/sssd.conf ]; then
    sssd=$(grep -i "domains" /etc/sssd/sssd.conf | cut -d '=' -f2)
    if [[ ! -z "$sssd" ]]; then
        echo "[✔] DOMAIN VAR (sssd): $sssd"
        exit 0
    fi
fi

# ==== 4. DNS SRV (GERÇEK AD TESTİ) ====
dns_domain=$(grep -E "search|domain" /etc/resolv.conf 2>/dev/null | awk '{print $2}' | head -n1)

if [[ ! -z "$dns_domain" ]]; then
    srv=$(dig +short _ldap._tcp.$dns_domain SRV 2>/dev/null)
    if [[ ! -z "$srv" ]]; then
        echo "[✔] DOMAIN VAR (SRV): $dns_domain"
        echo "$srv"
        exit 0
    fi
fi

# ==== 5. NETWORK DC DETECTION ====
ip=$(hostname -I | awk '{print $1}')
subnet=$(echo $ip | cut -d '.' -f1-3)

for i in $(seq 1 254); do
    host="$subnet.$i"

    (echo > /dev/tcp/$host/88) >/dev/null 2>&1 &&
    (echo > /dev/tcp/$host/389) >/dev/null 2>&1 &&
    (echo > /dev/tcp/$host/445) >/dev/null 2>&1 &&
    {
        echo "[✔] DOMAIN VAR (DC bulundu): $host"
        exit 0
    } &
done

wait

# ==== SON ====
echo "[✖] DOMAIN YOK"