#!/bin/bash

# Script de instalação do SSL Monitor Service
# Execute com privilégios de root: sudo ./install.sh

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

if [[ $EUID -ne 0 ]]; then
   error "Este script deve ser executado como root"
   exit 1
fi

log "Iniciando instalação do SSL Monitor Service..."

if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS=$ID
    VERSION=$VERSION_ID
else
    error "Não foi possível detectar o sistema operacional"
    exit 1
fi

log "Sistema detectado: $OS $VERSION"

install_dependencies() {
    log "Instalando dependências..."

    case $OS in
        ubuntu|debian)
            apt-get update
            apt-get install -y \
                build-essential \
                libcurl4-openssl-dev \
                libssl-dev \
                libmysqlclient-dev \
                libjson-c-dev \
                libssh2-1-dev \
                mysql-client \
                pkg-config
            ;;
        centos|rhel|fedora)
            if command -v dnf &> /dev/null; then
                dnf install -y \
                    gcc gcc-c++ make \
                    libcurl-devel \
                    openssl-devel \
                    mysql-devel \
                    json-c-devel \
                    libssh2-devel \
                    mysql \
                    pkgconfig
            else
                yum install -y \
                    gcc gcc-c++ make \
                    libcurl-devel \
                    openssl-devel \
                    mysql-devel \
                    json-c-devel \
                    libssh2-devel \
                    mysql \
                    pkgconfig
            fi
            ;;
        *)
            error "Sistema operacional não suportado: $OS"
            exit 1
            ;;
    esac
}

create_user() {
    log "Criando usuário ssl-monitor..."

    if ! id "ssl-monitor" &>/dev/null; then
        useradd --system --no-create-home --shell /bin/false ssl-monitor
        log "Usuário ssl-monitor criado"
    else
        log "Usuário ssl-monitor já existe"
    fi
}

create_directories() {
    log "Criando diretórios..."

    mkdir -p /etc/ssl-monitor
    mkdir -p /var/log/ssl-monitor
    mkdir -p /var/lib/ssl-monitor
    mkdir -p /usr/local/bin

    chown ssl-monitor:ssl-monitor /var/log/ssl-monitor
    chown ssl-monitor:ssl-monitor /var/lib/ssl-monitor
    chmod 755 /etc/ssl-monitor
    chmod 750 /var/log/ssl-monitor
    chmod 750 /var/lib/ssl-monitor
}

compile_program() {
    log "Compilando o programa..."

    if [ ! -f "ssl_monitor.c" ]; then
        error "Arquivo ssl_monitor.c não encontrado"
        exit 1
    fi

    gcc -Wall -Wextra -std=c99 -O2 \
        -I/usr/include/mysql \
        -I/usr/include/json-c \
        -I/usr/include/libssh2 \
        ssl_monitor.c \
        -o ssl_monitor \
        -lcurl -lssl -lcrypto -lmysqlclient -ljson-c -lssh2

    if [ $? -eq 0 ]; then
        log "Compilação bem-sucedida"
        cp ssl_monitor /usr/local/bin/
        chmod 755 /usr/local/bin/ssl_monitor
        chown root:root /usr/local/bin/ssl_monitor
    else
        error "Erro na compilação"
        exit 1
    fi
}

install_config() {
    log "Instalando arquivo de configuração..."

    cat > /etc/ssl-monitor/config.conf << 'EOF'
# Configuração do SSL Monitor Service

# Banco de dados
DB_HOST=localhost
DB_USER=ssl_user
DB_PASS=ssl_password_change_me
DB_NAME=ssl_monitor
DB_PORT=3306

# Teams Webhook
TEAMS_WEBHOOK_URL=https://outlook.office.com/webhook/YOUR_WEBHOOK_URL

# SSH
SSH_TIMEOUT=30
SSH_PORT=22

# Monitoramento
CHECK_INTERVAL=3600
ALERT_THRESHOLD_DAYS=14
MAX_RENEWAL_ATTEMPTS=3
ENABLE_AUTO_RENEWAL=1

# Log
LOG_LEVEL=info
LOG_FILE=/var/log/ssl-monitor/ssl_monitor.log
MAX_LOG_SIZE=10M
LOG_ROTATE_COUNT=5
EOF

    chown root:ssl-monitor /etc/ssl-monitor/config.conf
    chmod 640 /etc/ssl-monitor/config.conf
}

install_service() {
    log "Instalando serviço systemd..."

    if [ ! -f "ssl_monitor.service" ]; then
        warn "Arquivo ssl_monitor.service não encontrado, criando um padrão..."

        cat > /etc/systemd/system/ssl_monitor.service << 'EOF'
[Unit]
Description=SSL Certificate Monitor Service
Documentation=https://github.com/yourcompany/ssl-monitor
After=network.target mysql.service
Wants=mysql.service

[Service]
Type=simple
User=ssl-monitor
Group=ssl-monitor
ExecStart=/usr/local/bin/ssl_monitor
Restart=on-failure
RestartSec=30

# Configurações de segurança
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/log/ssl-monitor /var/lib/ssl-monitor

# Configurações de recursos
LimitNOFILE=65536
MemoryAccounting=true
MemoryMax=256M

# Variáveis de ambiente
Environment="SSL_MONITOR_CONFIG=/etc/ssl-monitor/config.conf"
Environment="SSL_MONITOR_LOG_LEVEL=info"

# Diretórios de trabalho
WorkingDirectory=/var/lib/ssl-monitor
StandardOutput=journal
StandardError=journal
SyslogIdentifier=ssl-monitor

[Install]
WantedBy=multi-user.target
EOF
    else
        cp ssl_monitor.service /etc/systemd/system/
    fi

    systemctl daemon-reload
    systemctl enable ssl_monitor
}

setup_logrotate() {
    log "Configurando rotação de logs..."

    cat > /etc/logrotate.d/ssl-monitor << 'EOF'
/var/log/ssl-monitor/*.log {
    daily
    missingok
    rotate 30
    compress
    delaycompress
    notifempty
    create 640 ssl-monitor ssl-monitor
    postrotate
        systemctl reload ssl_monitor 2>/dev/null || true
    endscript
}
EOF
}

setup_database() {
    log "Configuração do banco de dados..."

    echo -e "${BLUE}Por favor, configure o banco de dados manualmente:${NC}"
    echo "1. Execute o arquivo database_schema.sql no MySQL"
    echo "2. Altere a senha do usuário ssl_user no arquivo /etc/ssl-monitor/config.conf"
    echo "3. Configure a URL do webhook do Teams no arquivo de configuração"
    echo ""
    echo "Exemplo de comandos MySQL:"
    echo "mysql -u root -p < database_schema.sql"
    echo "mysql -u root -p -e \"ALTER USER 'ssl_user'@'localhost' IDENTIFIED BY 'nova_senha_segura';\""
}

setup_ssh() {
    log "Configuração de chaves SSH..."

    echo -e "${BLUE}Configure as chaves SSH:${NC}"
    echo "1. Gere um par de chaves SSH para o usuário ssl-monitor (se necessário):"
    echo "   sudo -u ssl-monitor ssh-keygen -t rsa -b 4096 -f /var/lib/ssl-monitor/.ssh/id_rsa"
    echo ""
    echo "2. Copie a chave pública para os servidores de destino:"
    echo "   ssh-copy-id -i /var/lib/ssl-monitor/.ssh/id_rsa.pub user@servidor"
    echo ""
    echo "3. Atualize o banco de dados com os caminhos corretos das chaves SSH"
}

show_status() {
    log "Instalação concluída!"
    echo ""
    echo -e "${GREEN}Status dos componentes:${NC}"
    echo -e "✅ Dependências instaladas"
    echo -e "✅ Usuário ssl-monitor criado"
    echo -e "✅ Diretórios criados"
    echo -e "✅ Programa compilado e instalado"
    echo -e "✅ Arquivo de configuração criado"
    echo -e "✅ Serviço systemd instalado"
    echo -e "✅ Logrotate configurado"
    echo ""
    echo -e "${YELLOW}Próximos passos:${NC}"
    echo "1. Configure o banco de dados (veja instruções acima)"
    echo "2. Configure as chaves SSH"
    echo "3. Edite /etc/ssl-monitor/config.conf com suas configurações"
    echo "4. Inicie o serviço: systemctl start ssl_monitor"
    echo "5. Verifique os logs: journalctl -u ssl_monitor -f"
    echo ""
    echo -e "${BLUE}Comandos úteis:${NC}"
    echo "systemctl status ssl_monitor    # Ver status"
    echo "systemctl start ssl_monitor     # Iniciar serviço"
    echo "systemctl stop ssl_monitor      # Parar serviço"
    echo "systemctl restart ssl_monitor   # Reiniciar serviço"
    echo "journalctl -u ssl_monitor -f    # Ver logs em tempo real"
}

main() {
    case "${1:-install}" in
        install)
            install_dependencies
            create_user
            create_directories
            compile_program
            install_config
            install_service
            setup_logrotate
            setup_database
            setup_ssh
            show_status
            ;;
        uninstall)
            log "Removendo SSL Monitor Service..."
            systemctl stop ssl_monitor 2>/dev/null || true
            systemctl disable ssl_monitor 2>/dev/null || true
            rm -f /etc/systemd/system/ssl_monitor.service
            rm -f /usr/local/bin/ssl_monitor
            rm -rf /etc/ssl-monitor
            rm -f /etc/logrotate.d/ssl-monitor
            systemctl daemon-reload
            log "SSL Monitor Service removido"
            warn "Usuário ssl-monitor, logs e dados mantidos"
            ;;
        update)
            log "Atualizando SSL Monitor Service..."
            compile_program
            systemctl restart ssl_monitor
            log "Atualização concluída"
            ;;
        *)
            echo "Uso: $0 {install|uninstall|update}"
            echo ""
            echo "Comandos:"
            echo "  install   - Instalar o serviço completo"
            echo "  uninstall - Remover o serviço"
            echo "  update    - Atualizar apenas o binário"
            exit 1
            ;;
    esac
}

main "$@"
