#!/bin/bash
# Linux Server Setup Script

# --- CONFIGURATION VARIABLES ---
SERVER_HOSTNAME="test"
# MYSQL_USER="root"
# MYSQL_DB="databasename"
# MYSQL_PASS="PASSWORD"
DOMAIN="domain.com"
DOCUMENT_ROOT="/var/www/html"
EMAIL="info@domain.com"
SSH_PORT="22"
ADMIN_IP="YOUR_IP_ADDRESS"

# File paths
APACHE_CONF="/etc/apache2/sites-available/$DOMAIN.conf"
SSH_CONFIG="/etc/ssh/sshd_config"

echo "=============================================================================="
echo "STARTING INSTALL, UPDATES AND UPGRADES"
echo "=============================================================================="

hostnamectl set-hostname "$SERVER_HOSTNAME"
if grep -q "^127.0.1.1" /etc/hosts; then
    sed -i "s/^127.0.1.1.*/127.0.1.1 $SERVER_HOSTNAME/" /etc/hosts
else
    echo "127.0.1.1 $SERVER_HOSTNAME" >> /etc/hosts
fi

cd ~
apt update
apt upgrade -y
apt autoremove -y

# --- SYSTEM UPDATES ---
export DEBIAN_FRONTEND=noninteractive
apt update && apt upgrade -y

echo "=============================================================================="
echo "PRE-INSTALLS"
echo "=============================================================================="

apt install -y curl wget ufw git fail2ban htop unzip net-tools \
    software-properties-common unattended-upgrades apt-listchanges \
    libpam-pwquality ca-certificates lsb-release apt-transport-https

echo "=============================================================================="
echo "AUTO UPDATES"
echo "=============================================================================="

# --- AUTOMATIC SECURITY UPDATES ---
cat <<EOF > /etc/apt/apt.conf.d/50unattended-upgrades
Unattended-Upgrade::Allowed-Origins {
    "\${distro_id}:\${distro_codename}-security";
    "\${distro_id}ESMApps:\${distro_codename}-apps-security";
    "\${distro_id}ESM:\${distro_codename}-infra-security";
};
Unattended-Upgrade::AutoFixInterruptedDpkg "true";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::SyslogEnable "true";
EOF

cat <<EOF > /etc/apt/apt.conf.d/20auto-upgrades
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::AutocleanInterval "7";
APT::Periodic::Unattended-Upgrade "1";
EOF

systemctl enable unattended-upgrades
systemctl start unattended-upgrades

echo "=============================================================================="
echo "UFW CONFIG"
echo "=============================================================================="
# --- FIREWALL CONFIGURATION (UFW) ---
ufw --force reset
ufw default deny incoming
ufw default allow outgoing

# Critical: Allow SSH from admin IP before enabling firewall
ufw allow from $ADMIN_IP to any port $SSH_PORT proto tcp comment 'SSH-Admin'

# Web traffic
ufw allow 80/tcp comment 'HTTP'
ufw allow 443/tcp comment 'HTTPS'

# Enable with force flag
echo "y" | ufw enable
ufw status numbered

echo "=============================================================================="
echo "FAIL2BAN"
echo "=============================================================================="
# --- FAIL2BAN CONFIGURATION ---
cat <<EOF > /etc/fail2ban/jail.local
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 3
destemail = $EMAIL
sendername = Fail2Ban-$(hostname)
action = %(action_mwl)s
ignoreip = 127.0.0.1/8 ::1 $ADMIN_IP

[sshd]
enabled = true
port = $SSH_PORT
logpath = /var/log/auth.log
maxretry = 3
bantime = 7200

[apache-auth]
enabled = true
port = http,https
logpath = /var/log/apache2/*error.log
maxretry = 3

[apache-badbots]
enabled = true
port = http,https
logpath = /var/log/apache2/*access.log
maxretry = 2

[apache-noscript]
enabled = true
port = http,https
logpath = /var/log/apache2/*error.log
maxretry = 5

[apache-overflows]
enabled = true
port = http,https
logpath = /var/log/apache2/*error.log
maxretry = 2

[apache-nohome]
enabled = true
port = http,https
logpath = /var/log/apache2/*error.log
maxretry = 2

[apache-botsearch]
enabled = true
port = http,https
logpath = /var/log/apache2/*error.log
maxretry = 2
EOF

echo "=============================================================================="
echo "PHP"
echo "=============================================================================="
# --- PHP INSTALLATION ---
add-apt-repository ppa:ondrej/php -y
apt update

echo "=============================================================================="
echo "REMOVING UNUSED SOFTWARE"
echo "=============================================================================="

# Disable unnecessary services first

apt-mark manual rsyslog cron logrotate >/dev/null 2>&1 || true

# systemctl disable avahi-daemon
# systemctl disable cups
# systemctl disable bluetooth
apt remove -y ubuntu-kernel-accessories ubuntu-standard
apt autoremove -y
apt remove -y eatmydata telnet inetutils-telnet swaks webalizer bpfcc-tools bpftrace bpfmon strace trace-cmd apport 
apt remove -y tnftp procmail rmail ruby-net-telnet arp-scan xclip sosreport 
apt remove -y lxd-agent-loader lxd-installer multipath-tools
apt remove -y bpfcc-tools bpftrace bpfmon bpfcc-lua
apt-mark hold bpfcc-tools bpftrace bpfmon
apt autoremove -y

echo "=============================================================================="
echo "PRIME SERVER WITH SOFTWARE"
echo "=============================================================================="
# Prime server with software packages
apt install -y apache2 apache2-utils libapache2-mod-evasive libapache2-mod-qos
apt install -y certbot python3-certbot-apache
apt install -y curl wget git htop unzip nano net-tools logwatch
apt install -y postfix
apt install -y lynis opendkim
apt install -y libpam-pwquality mailutils jq
apt install -y apparmor apparmor-utils auditd ssh-audit apt-listchanges libpam-tmpdir

apt install -y php8.4 php8.4-cli php8.4-common php8.4-mysql php8.4-redis php8.4-curl php8.4-mbstring php8.4-xml 
apt install -y php8.4-zip php8.4-intl php8.4-soap php8.4-bcmath php8.4-gd php8.4-imagick imagemagick php8.4-common 
apt install -y php8.4-ldap php8.4-pgsql php8.4-sqlite3 php8.4-xdebug php8.4-bz2

apt install -y php8.4-fpm
a2enmod proxy_fcgi setenvif
a2enconf php8.4-fpm
systemctl restart apache2

# Needed if you are a debian developer... otherwise comment it.
# apt install -y dput devscripts build-essential dpkg-dev debhelper

echo "=============================================================================="
echo "DISABLE IPV6"
echo "=============================================================================="
# Disable IPv6
cat <<EOF > /etc/systemd/system/disable-ipv6.service
[Unit]
Description=Disable IPv6 on all interfaces
After=network-pre.target
Wants=network-pre.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/sysctl -w net.ipv6.conf.all.disable_ipv6=1
ExecStart=/usr/sbin/sysctl -w net.ipv6.conf.default.disable_ipv6=1
ExecStart=/usr/sbin/sysctl -w net.ipv6.conf.lo.disable_ipv6=1
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable disable-ipv6.service
systemctl start disable-ipv6.service

cat <<EOF > /etc/sysctl.d/99-custom.conf
net.ipv6.conf.all.disable_ipv6 = 1
# Disables IPv6 on ALL network interfaces (current and future)

net.ipv6.conf.default.disable_ipv6 = 1  
# Disables IPv6 on any NEW interfaces that get created

net.ipv6.conf.lo.disable_ipv6 = 1
# Disables IPv6 on loopback (localhost)
# Some apps use ::1 (IPv6 localhost), this breaks that
EOF

sysctl --system
ip -6 addr show  

echo "=============================================================================="
echo "PHP HARDENING"
echo "=============================================================================="
# PHP hardening
PHP_INI="/etc/php/8.4/apache2/php.ini"
if [ -f "$PHP_INI" ]; then
    cp "$PHP_INI" "${PHP_INI}.backup"
    sed -i 's/^expose_php = On/expose_php = Off/' "$PHP_INI"
    sed -i 's/^;date.timezone =.*/date.timezone = UTC/' "$PHP_INI"
    sed -i 's/^upload_max_filesize =.*/upload_max_filesize = 20M/' "$PHP_INI"
    sed -i 's/^post_max_size =.*/post_max_size = 25M/' "$PHP_INI"
    sed -i 's/^memory_limit =.*/memory_limit = 256M/' "$PHP_INI"
    sed -i 's/^max_execution_time =.*/max_execution_time = 60/' "$PHP_INI"
    sed -i 's/^display_errors =.*/display_errors = Off/' "$PHP_INI"
    sed -i 's/^;cgi.fix_pathinfo=1/cgi.fix_pathinfo=0/' "$PHP_INI"
fi

php -v

echo "=============================================================================="
echo "APACHE CONFIG"
echo "=============================================================================="
# --- APACHE ---
# Backup original configs
cp /etc/apache2/apache2.conf /etc/apache2/apache2.conf.backup
cp /etc/apache2/conf-available/security.conf /etc/apache2/conf-available/security.conf.backup

# Apache security configuration
cat <<EOF > /etc/apache2/conf-available/security.conf
ServerTokens Prod
ServerSignature Off
TraceEnable Off
FileETag None

<Directory />
    Options -Indexes -Includes
    AllowOverride None
    Require all denied
</Directory>

<DirectoryMatch "/\.git">
    Require all denied
</DirectoryMatch>

<FilesMatch "^\.">
    Require all denied
</FilesMatch>
EOF

# Security headers
cat <<'EOF' > /etc/apache2/conf-available/security-headers.conf
<IfModule mod_headers.c>
    # Prevent clickjacking
    Header always set X-Frame-Options "SAMEORIGIN"
    
    # Prevent MIME sniffing
    Header always set X-Content-Type-Options "nosniff"
    
    # Referrer Policy
    Header always set Referrer-Policy "strict-origin-when-cross-origin"
    
    # Content Security Policy (adjust as needed)
    # Header always set Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' data:;"
    
    # Remove X-Powered-By header
    Header unset X-Powered-By
</IfModule>
EOF

# Disable directory listing globally
sed -i 's/Options Indexes FollowSymLinks/Options -Indexes +FollowSymLinks/' /etc/apache2/apache2.conf

# Enable required modules
a2enmod headers ssl rewrite expires deflate

# Enable security configurations
a2enconf security security-headers

echo "=============================================================================="
echo "MOD-EVASIVE"
echo "=============================================================================="

# --- MODEVASIVE CONFIGURATION ---
mkdir -p /var/log/mod_evasive
chown -R www-data:www-data /var/log/mod_evasive

cat <<EOF > /etc/apache2/mods-available/evasive.conf
<IfModule mod_evasive20.c>
    DOSHashTableSize 3097
    DOSPageCount 5
    DOSPageInterval 1
    DOSSiteCount 100
    DOSSiteInterval 1
    DOSBlockingPeriod 60
    DOSEmailNotify $EMAIL
    DOSLogDir /var/log/mod_evasive
    DOSWhitelist 127.0.0.1
    DOSWhitelist ::1
    DOSWhitelist $ADMIN_IP
</IfModule>
EOF

a2enmod evasive

# Test Apache configuration
apache2ctl configtest

echo "=============================================================================="
echo "MYSQL"
echo "=============================================================================="
# --- MYSQL INSTALLATION & HARDENING ---
# apt install -y mysql-server

# Wait for MySQL to be ready
# sleep 3

# Secure MySQL installation (non-interactive)
# mysql -e "DELETE FROM mysql.user WHERE User='';"
# mysql -e "DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');"
# mysql -e "DROP DATABASE IF EXISTS test;"
# mysql -e "DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';"
# mysql -e "ALTER USER 'root'@'localhost' IDENTIFIED WITH caching_sha2_password BY '$MYSQL_PASS';"
# mysql -e "FLUSH PRIVILEGES;"

# Create application database and user
# mysql -u root -p"$MYSQL_PASS" <<MYSQL_SCRIPT
# CREATE DATABASE IF NOT EXISTS $MYSQL_DB CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
# CREATE USER IF NOT EXISTS '$MYSQL_USER'@'localhost' IDENTIFIED BY '$MYSQL_PASS';
# GRANT ALL PRIVILEGES ON $MYSQL_DB.* TO '$MYSQL_USER'@'localhost';
# FLUSH PRIVILEGES;
# SELECT User, Host FROM mysql.user;
# SHOW DATABASES;
# MYSQL_SCRIPT

# Bind MySQL to localhost only
# sed -i 's/^bind-address.*/bind-address = 127.0.0.1/' /etc/mysql/mysql.conf.d/mysqld.cnf
# sed -i 's/^mysqlx-bind-address.*/mysqlx-bind-address = 127.0.0.1/' /etc/mysql/mysql.conf.d/mysqld.cnf

# systemctl restart mysql
# systemctl enable mysql

echo "=============================================================================="
echo "KERNEL HARDENING"
echo "=============================================================================="
# --- KERNEL HARDENING FOR DDOS PROTECTION ---
cat <<EOF > /etc/sysctl.d/99-hardening.conf
# IP Spoofing protection
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Ignore ICMP broadcast requests
net.ipv4.icmp_echo_ignore_broadcasts = 1

# Disable source packet routing
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

# Ignore send redirects
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0

# SYN flood protection
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 2048
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_syn_retries = 5

# Log Martians (packets with impossible addresses)
net.ipv4.conf.all.log_martians = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1

# Ignore ICMP redirects
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0

# Ignore Directed pings
net.ipv4.icmp_echo_ignore_all = 0

# Increase system file descriptor limit
fs.file-max = 65535

# Discourage Linux from swapping idle processes
vm.swappiness = 10

# Increase ephemeral port range
net.ipv4.ip_local_port_range = 1024 65535

# Decrease TIME_WAIT seconds
net.ipv4.tcp_fin_timeout = 15

# Connection tracking
net.netfilter.nf_conntrack_max = 1000000
EOF

sysctl --system

echo "=============================================================================="
echo "SSH HARDENING"
echo "=============================================================================="

# Backup SSH config
cp "$SSH_CONFIG" "${SSH_CONFIG}.hardened.backup"

cat <<EOF > "$SSH_CONFIG"
# SSH Hardened Configuration
Port $SSH_PORT
Protocol 2
HostKey /etc/ssh/ssh_host_rsa_key
HostKey /etc/ssh/ssh_host_ecdsa_key
HostKey /etc/ssh/ssh_host_ed25519_key

# Authentication
PermitRootLogin yes
PubkeyAuthentication yes
PasswordAuthentication no
PermitEmptyPasswords no
ChallengeResponseAuthentication no
UsePAM yes

# Security settings
MaxAuthTries 3
MaxSessions 2
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2

# Disable dangerous features
X11Forwarding no
AllowTcpForwarding no
PermitTunnel no
AllowAgentForwarding no

# Logging
SyslogFacility AUTH
LogLevel VERBOSE

# Other security options
StrictModes yes
IgnoreRhosts yes
HostbasedAuthentication no
PermitUserEnvironment no
Compression no

# Banner
Banner /etc/ssh/banner

# Allowed users (uncomment and modify as needed)
# AllowUsers deployuser
EOF

# Create SSH banner
cat <<'EOF' > /etc/ssh/banner
***************************************************************************
                            AUTHORIZED ACCESS ONLY
                            
Unauthorized access to this system is forbidden and will be prosecuted by law.
By accessing this system, you agree that your actions may be monitored.

***************************************************************************
EOF

echo "=============================================================================="
echo "DOMAIN SETUP"
echo "=============================================================================="

if [ ! -f "$APACHE_CONF" ]; then
    cat <<EOF > "$APACHE_CONF"
<VirtualHost *:80>
    ServerName $DOMAIN
    ServerAlias www.$DOMAIN
    DocumentRoot $DOCUMENT_ROOT
    
    <Directory $DOCUMENT_ROOT>
        Options -Indexes +FollowSymLinks -MultiViews
        AllowOverride All
        Require all granted
    </Directory>
    
    # Logging
    ErrorLog \${APACHE_LOG_DIR}/${DOMAIN}_error.log
    CustomLog \${APACHE_LOG_DIR}/${DOMAIN}_access.log combined
    
    # Security headers will be applied via conf
</VirtualHost>
EOF

    a2ensite "$DOMAIN.conf"
    a2dissite 000-default.conf
fi

# --- SSL CERTIFICATE ---
# Ensure Apache is running
systemctl restart apache2

echo "=============================================================================="
echo "CERTBOT"
echo "=============================================================================="
# Get SSL certificate
certbot --apache -d "$DOMAIN" -d "www.$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect --hsts

# Enable auto-renewal
systemctl enable certbot.timer
systemctl start certbot.timer

# Test renewal
certbot renew --dry-run

# --- FILE PERMISSIONS ---

chown -R www-data:www-data ${DOCUMENT_ROOT}
find ${DOCUMENT_ROOT} -type d -exec chmod 755 {} \;
find ${DOCUMENT_ROOT} -type f -exec chmod 644 {} \;

# Secure sensitive files
chmod 600 /etc/mysql/mysql.conf.d/mysqld.cnf

echo "=============================================================================="
echo "LYNIS & LOGWATCH"
echo "=============================================================================="
# --- INSTALL SECURITY AUDIT TOOLS ---
apt install -y lynis

# --- LOGWATCH FOR LOG MONITORING ---
apt install -y logwatch

cat <<EOF > /etc/cron.daily/00logwatch
#!/bin/bash
/usr/sbin/logwatch --output mail --mailto $EMAIL --detail high --service all --range today
EOF

chmod +x /etc/cron.daily/00logwatch

# --- RESTART ALL SERVICES ---
echo "=============================================================================="
echo "FINISH"
echo "=============================================================================="
# Finally, finish priming.
a2enmod headers ssl rewrite expires deflate proxy proxy_http proxy_wstunnel
a2enconf security security-headers

systemctl restart apache2
systemctl restart mysql
systemctl enable fail2ban
systemctl start fail2ban
sleep 2
fail2ban-client status
