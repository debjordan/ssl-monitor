Here is the full translation to English:

---

# **SSL Certificate Monitor Service**

A robust C service for automatic monitoring and renewal of SSL/TLS certificates.

## Features

* **Automatic Monitoring**: Checks SSL certificates directly from domains
* **Database Integration**: Stores domain information in MySQL
* **Microsoft Teams Alerts**: Automatic notifications when certificates are close to expiring
* **Automatic Renewal**: Executes Certbot commands via SSH to renew certificates
* **Detailed Logs**: Full logging system with automatic rotation
* **Systemd Service**: Runs as a system daemon
* **Flexible Configuration**: Centralized configuration file

## Requirements

### System Dependencies

* **Operating System**: Ubuntu 18.04+, Debian 10+, CentOS 7+, or RHEL 7+
* **Compiler**: GCC with C99 support
* **Database**: MySQL 5.7+ or MariaDB 10.2+

### Development Libraries

```bash
# Ubuntu/Debian
sudo apt-get install -y \
    build-essential \
    libcurl4-openssl-dev \
    libssl-dev \
    libmysqlclient-dev \
    libjson-c-dev \
    libssh2-1-dev \
    mysql-client \
    pkg-config

# CentOS/RHEL
sudo yum install -y \
    gcc gcc-c++ make \
    libcurl-devel \
    openssl-devel \
    mysql-devel \
    json-c-devel \
    libssh2-devel \
    mysql \
    pkgconfig
```

## Installation

### Method 1: Automatic Installation

```bash
# Clone or download files
git clone <repository-url>
cd ssl-monitor

# Run installation script
sudo ./install.sh install
```

### Method 2: Manual Installation

```bash
# 1. Compile the program
make

# 2. Install dependencies
make install-deps

# 3. Install the service
sudo make install
```

## Configuration

### 1. Database

Run the SQL script to create the tables:

```bash
mysql -u root -p < database_schema.sql
```

Change the SSL user password:

```sql
ALTER USER 'ssl_user'@'localhost' IDENTIFIED BY '****';
```

### 2. Configuration File

Edit `/etc/ssl-monitor/config.conf`:

```ini
# Database
DB_HOST=localhost
DB_USER=ssl_user
DB_PASS=****
DB_NAME=ssl_monitor
DB_PORT=3306

# Teams Webhook
TEAMS_WEBHOOK_URL=https://outlook.office.com/webhook/YOUR_WEBHOOK_URL

# Monitoring settings
CHECK_INTERVAL=3600          # Interval in seconds (1 hour)
ALERT_THRESHOLD_DAYS=14      # Trigger alert when X days remain
MAX_RENEWAL_ATTEMPTS=3       # Max renewal attempts
ENABLE_AUTO_RENEWAL=1        # 1=enabled, 0=disabled

# Logs
LOG_LEVEL=info
LOG_FILE=/var/log/ssl-monitor/ssl_monitor.log
```

### 3. Configure Microsoft Teams Webhook

1. In Teams, go to the desired channel
2. Click on the three dots (...) → Connectors
3. Look for "Incoming Webhook" and configure it
4. Copy the generated URL into the configuration file

### 4. Configure SSH Keys

```bash
# Generate SSH key for ssl-monitor user
sudo -u ssl-monitor ssh-keygen -t rsa -b 4096 -f /var/lib/ssl-monitor/.ssh/id_rsa

# Copy public key to servers
ssh-copy-id -i /var/lib/ssl-monitor/.ssh/id_rsa.pub user@server.com
```

### 5. Add Domains

```sql
INSERT INTO domains (domain, server_ip, ssh_user, ssh_key) VALUES
('example.com', '192.168.1.100', 'root', '/var/lib/ssl-monitor/.ssh/id_rsa'),
('api.example.com', '192.168.1.101', 'ubuntu', '/var/lib/ssl-monitor/.ssh/id_rsa');
```

## 🔧 Usage

### Manage the Service

```bash
# Start service
sudo systemctl start ssl_monitor

# Stop service
sudo systemctl stop ssl_monitor

# Restart service
sudo systemctl restart ssl_monitor

# Check status
sudo systemctl status ssl_monitor

# Enable autostart
sudo systemctl enable ssl_monitor
```

### Monitor Logs

```bash
# Real-time logs
sudo journalctl -u ssl_monitor -f

# Last 100 lines
sudo journalctl -u ssl_monitor -n 100

# Specific log file
sudo tail -f /var/log/ssl-monitor/ssl_monitor.log
```

### Run Manually (Debug)

```bash
# Run a manual check
sudo -u ssl-monitor /usr/local/bin/ssl_monitor

# Run with a specific config
sudo -u ssl-monitor SSL_MONITOR_CONFIG=/path/to/config.conf /usr/local/bin/ssl_monitor
```

## Monitoring and Reports

### Useful SQL Queries

```sql
-- View status of all domains
SELECT * FROM ssl_status_report;

-- Domains close to expiration
SELECT domain, days_until_expiry, expiry_date
FROM ssl_status_report
WHERE days_until_expiry <= 30
ORDER BY days_until_expiry;

-- Check history
SELECT d.domain, sc.check_date, sc.days_until_expiry, sc.status
FROM domains d
JOIN ssl_checks sc ON d.id = sc.domain_id
WHERE d.domain = 'example.com'
ORDER BY sc.check_date DESC
LIMIT 10;

-- General statistics
SELECT
    COUNT(*) as total_domains,
    SUM(CASE WHEN days_until_expiry <= 7 THEN 1 ELSE 0 END) as critical,
    SUM(CASE WHEN days_until_expiry BETWEEN 8 AND 14 THEN 1 ELSE 0 END) as warning,
    SUM(CASE WHEN days_until_expiry BETWEEN 15 AND 30 THEN 1 ELSE 0 END) as attention
FROM ssl_status_report;
```

### Simple Dashboard (Optional)

Create an HTML dashboard script:

```bash
#!/bin/bash
# dashboard.sh - Generate simple HTML report

mysql -u ssl_user -p ssl_monitor -H -e "
SELECT
    domain as 'Domain',
    CASE
        WHEN days_until_expiry <= 0 THEN 'EXPIRED'
        WHEN days_until_expiry <= 7 THEN 'CRITICAL'
        WHEN days_until_expiry <= 14 THEN 'ALERT'
        WHEN days_until_expiry <= 30 THEN 'ATTENTION'
        ELSE 'OK'
    END as 'Status',
    days_until_expiry as 'Days Remaining',
    expiry_date as 'Expiration Date',
    last_check as 'Last Check'
FROM ssl_status_report
ORDER BY days_until_expiry;
" > /var/www/html/ssl-report.html
```

## 🧪 Tests

Run automated tests:

```bash
# Run all tests
./test.sh all

# Run specific tests
./test.sh compile    # Compilation test
./test.sh db         # Database test
./test.sh ssl        # SSL verification test
./test.sh webhook    # Webhook test
```

## 🔒 Security

### Security Recommendations

1. **File Permissions**:

   ```bash
   sudo chmod 600 /etc/ssl-monitor/config.conf
   sudo chmod 600 /var/lib/ssl-monitor/.ssh/id_rsa
   ```

2. **Dedicated User**: The service runs as the `ssl-monitor` user with minimal privileges

3. **SSH Keys**: Use dedicated SSH keys exclusively for certificate renewal

4. **Webhook**: Use HTTPS for Teams webhooks

5. **Database**: Enable SSL connections to MySQL in production

### Firewall

```bash
# Allow outbound HTTPS (443)
sudo ufw allow out 443/tcp

# Allow outbound SSH connections to remote servers
sudo ufw allow out 22/tcp
```

## File Structure

```
/usr/local/bin/ssl_monitor              # Main binary
/etc/ssl-monitor/
    ├── config.conf                     # Main configuration
/var/lib/ssl-monitor/
    ├── .ssh/
    │   ├── id_rsa                      # SSH private key
    │   └── id_rsa.pub                  # SSH public key
/var/log/ssl-monitor/
    ├── ssl_monitor.log                 # Main log
    └── ssl_monitor.log.1               # Rotated logs
/etc/systemd/system/ssl_monitor.service # Service file
/etc/logrotate.d/ssl-monitor            # Logrotate config
```

## 🐛 Troubleshooting

### Common Issues

1. **Compilation Error**:

   ```bash
   # Check dependencies
   ./test.sh compile

   # Install missing dependencies
   make install-deps
   ```

2. **Database Connection Error**:

   ```bash
   # Test connection manually
   mysql -u ssl_user -p ssl_monitor -e "SELECT 1;"

   # Check settings
   grep DB_ /etc/ssl-monitor/config.conf
   ```

3. **SSL Verification Error**:

   ```bash
   # Test manually
   openssl s_client -connect example.com:443 -servername example.com

   # Check connectivity
   curl -I https://example.com
   ```

4. **Webhook Not Working**:

   ```bash
   # Test webhook manually
   curl -X POST "YOUR_WEBHOOK_URL" \
        -H "Content-Type: application/json" \
        -d '{"text":"Test"}'
   ```

5. **SSH Failing**:

   ```bash
   # Test SSH connection
   sudo -u ssl-monitor ssh -i /var/lib/ssl-monitor/.ssh/id_rsa user@server

   # Check key permissions
   ls -la /var/lib/ssl-monitor/.ssh/
   ```

### Debug Logs

```bash
# Enable detailed logs
LOG_LEVEL=debug

# Restart service
sudo systemctl restart ssl_monitor

# Follow logs
sudo journalctl -u ssl_monitor -f
```

## 📚 References

* OpenSSL Documentation
* libcurl Documentation
* MySQL C API
* libssh2 Documentation
* Certbot Documentation

## ✨ Changelog

### v1.0.0 (2025-01-XX)

* Initial release
* Automatic SSL certificate verification
* Microsoft Teams alerts
* Automatic renewal via Certbot
* Logging and reporting system
* Systemd service execution

---

**Built with ❤️ to automate SSL certificate management**
