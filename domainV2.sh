#!/bin/bash

# ==== COLORS ====
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}========== ELITE DOMAIN RECON TOOL ==========${NC}\n"

domains=()
confidence=0
dc_found=0
results_file="domain_results.json"

add_domain() {
    d=$1
    if [[ ! " ${domains[@]} " =~ " ${d} " ]]; then
        domains+=("$d")
    fi
}

log_good() { echo -e "${GREEN}[+] $1${NC}"; }
log_warn() { echo -e "${YELLOW}[!] $1${NC}"; }
log_bad()  { echo -e "${RED}[-] $1${NC}"; }

# ==== NETWORK INFO ====
ip=$(hostname -I 2>/dev/null | awk '{print $1}')
subnet=$(echo $ip | cut -d '.' -f1-3)

log_good "Local IP: $ip"
log_good "Subnet: $subnet.0/24"

# ==== 1. HOSTNAME ====
fqdn=$(hostname -f 2>/dev/null)
if [[ "$fqdn" == *.* ]]; then
    log_good "FQDN: $fqdn"
    domain=$(echo "$fqdn" | cut -d '.' -f2-)
    add_domain "$domain"
    ((confidence+=2))
fi

# ==== 2. DNS ====
if [ -f /etc/resolv.conf ]; then
    dns_domains=$(grep -E "search|domain" /etc/resolv.conf | awk '{print $2}')
    for d in $dns_domains; do
        log_good "DNS Domain: $d"
        add_domain "$d"
        ((confidence+=2))
    done
fi

# ==== 3. KERBEROS ====
if [ -f /etc/krb5.conf ]; then
    krb=$(grep -i "default_realm" /etc/krb5.conf | awk '{print $3}')
    if [ ! -z "$krb" ]; then
        log_good "Kerberos Realm: $krb"
        add_domain "$krb"
        ((confidence+=3))
    fi
fi

# ==== 4. SSSD ====
if [ -f /etc/sssd/sssd.conf ]; then
    sssd=$(grep -i "domains" /etc/sssd/sssd.conf | cut -d '=' -f2)
    for d in $sssd; do
        log_good "SSSD Domain: $d"
        add_domain "$d"
        ((confidence+=3))
    done
fi

# ==== 5. named.conf ====
if [ -f /etc/named.conf ]; then
    zones=$(grep -i "zone" /etc/named.conf | awk -F '"' '{print $2}')
    for z in $zones; do
        log_good "DNS Zone: $z"
        add_domain "$z"
        ((confidence+=3))
    done
fi

# ==== 6. SRV QUERY ====
for d in "${domains[@]}"; do
    srv=$(dig +short _ldap._tcp.$d SRV 2>/dev/null)
    if [ ! -z "$srv" ]; then
        log_good "DC bulundu ($d)"
        echo "$srv"
        ((confidence+=4))
        dc_found=1
    fi
done

# ==== 7. FAST PORT SCAN (THREADED) ====
log_warn "Quick network scan başlıyor..."

scan_host() {
    host=$1

    (echo > /dev/tcp/$host/389) >/dev/null 2>&1 && log_good "LDAP: $host" && dc_found=1
    (echo > /dev/tcp/$host/445) >/dev/null 2>&1 && log_warn "SMB: $host"
    (echo > /dev/tcp/$host/88)  >/dev/null 2>&1 && log_good "Kerberos: $host"
}

for i in $(seq 1 254); do
    scan_host "$subnet.$i" &
done
wait

# ==== JSON OUTPUT ====
echo "{" > $results_file
echo '  "domains": [' >> $results_file
for d in "${domains[@]}"; do
    echo "    \"$d\"," >> $results_file
done
echo "  ]," >> $results_file
echo "  \"confidence\": $confidence," >> $results_file
echo "  \"dc_found\": $dc_found" >> $results_file
echo "}" >> $results_file

# ==== RESULT ====
echo -e "\n${BLUE}========== SONUÇ ==========${NC}"

if [ ${#domains[@]} -gt 0 ]; then
    echo -e "${GREEN}[✔] DOMAINLER:${NC}"
    for d in "${domains[@]}"; do
        echo "   - $d"
    done
fi

if [ $dc_found -eq 1 ]; then
    echo -e "${GREEN}[🔥] DOMAIN CONTROLLER TESPİT EDİLDİ!${NC}"
    ((confidence+=5))
fi

if [ $confidence -ge 12 ]; then
    echo -e "${GREEN}[✔] HIGH CONFIDENCE: Domain var${NC}"
elif [ $confidence -ge 6 ]; then
    echo -e "${YELLOW}[!] MEDIUM CONFIDENCE${NC}"
elif [ $confidence -gt 0 ]; then
    echo -e "${YELLOW}[?] LOW CONFIDENCE${NC}"
else
    echo -e "${RED}[✖] Domain bulunamadı${NC}"
fi

# ==== NEXT STEPS (GUIDE) ====
echo -e "\n${BLUE}========== NEXT STEPS ==========${NC}"

if [ $dc_found -eq 1 ]; then
    echo -e "${GREEN}[*] AD keşfi başlatılabilir:${NC}"
    echo "  - enum4linux -a <ip>"
    echo "  - crackmapexec smb <subnet>/24"
    echo "  - ldapsearch -x -h <dc_ip>"
    echo "  - kerbrute userenum"
else
    echo -e "${YELLOW}[*] Domain yoksa:${NC}"
    echo "  - Local privilege escalation"
    echo "  - Credential hunting (/home, /var, configs)"
fi

echo -e "\n${BLUE}JSON çıktısı:${NC} $results_file"