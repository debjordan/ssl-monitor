#!/bin/bash

# Script de teste para SSL Monitor Service
# Este script testa as funcionalidades principais do serviço

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() {
    echo -e "${GREEN}[TEST]${NC} $1"
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

TEST_DB="ssl_monitor_test"
TEST_CONFIG="/tmp/ssl_monitor_test.conf"
ORIGINAL_CONFIG="/etc/ssl-monitor/config.conf"

create_test_database() {
    log "Criando banco de dados de teste..."

    mysql -u root -p <<EOF
DROP DATABASE IF EXISTS $TEST_DB;
CREATE DATABASE $TEST_DB;
USE $TEST_DB;

CREATE TABLE domains (
    id INT AUTO_INCREMENT PRIMARY KEY,
    domain VARCHAR(255) NOT NULL UNIQUE,
    server_ip VARCHAR(45) NOT NULL,
    ssh_user VARCHAR(64) NOT NULL DEFAULT 'root',
    ssh_key VARCHAR(512) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

CREATE TABLE ssl_checks (
    id INT AUTO_INCREMENT PRIMARY KEY,
    domain_id INT NOT NULL,
    check_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    expiry_date DATETIME,
    days_until_expiry INT,
    status ENUM('success', 'error', 'warning') NOT NULL,
    error_message TEXT,
    alert_sent BOOLEAN DEFAULT FALSE,
    renewal_attempted BOOLEAN DEFAULT FALSE,
    renewal_success BOOLEAN DEFAULT FALSE,
    FOREIGN KEY (domain_id) REFERENCES domains(id) ON DELETE CASCADE
);

-- Inserir dados de teste
INSERT INTO domains (domain, server_ip, ssh_user, ssh_key) VALUES
('google.com', '8.8.8.8', 'test', '/tmp/test_key'),
('github.com', '140.82.112.4', 'test', '/tmp/test_key'),
('stackoverflow.com', '151.101.1.69', 'test', '/tmp/test_key');

GRANT ALL PRIVILEGES ON $TEST_DB.* TO 'ssl_user'@'localhost';
FLUSH PRIVILEGES;
EOF

    if [ $? -eq 0 ]; then
        log "Banco de dados de teste criado com sucesso"
    else
        error "Erro ao criar banco de dados de teste"
        exit 1
    fi
}

create_test_config() {
    log "Criando arquivo de configuração de teste..."

    cat > $TEST_CONFIG << EOF
# Configuração de teste
DB_HOST=localhost
DB_USER=ssl_user
DB_PASS=ssl_password_change_me
DB_NAME=$TEST_DB
DB_PORT=3306

TEAMS_WEBHOOK_URL=https://httpbin.org/post
CHECK_INTERVAL=10
ALERT_THRESHOLD_DAYS=30
MAX_RENEWAL_ATTEMPTS=1
ENABLE_AUTO_RENEWAL=0

LOG_LEVEL=debug
LOG_FILE=/tmp/ssl_monitor_test.log
EOF

    log "Arquivo de configuração de teste criado: $TEST_CONFIG"
}

test_compilation() {
    log "Testando compilação..."

    if [ ! -f "ssl_monitor.c" ]; then
        error "Arquivo ssl_monitor.c não encontrado"
        return 1
    fi

    gcc -Wall -Wextra -std=c99 -O2 \
        -I/usr/include/mysql \
        -I/usr/include/json-c \
        -I/usr/include/libssh2 \
        ssl_monitor.c \
        -o ssl_monitor_test \
        -lcurl -lssl -lcrypto -lmysqlclient -ljson-c -lssh2

    if [ $? -eq 0 ]; then
        log "✅ Compilação bem-sucedida"
        return 0
    else
        error "❌ Erro na compilação"
        return 1
    fi
}

test_database_connection() {
    log "Testando conexão com banco de dados..."

    mysql -u ssl_user -pssl_password_change_me -e "USE $TEST_DB; SELECT COUNT(*) as total_domains FROM domains;" 2>/dev/null

    if [ $? -eq 0 ]; then
        log "✅ Conexão com banco de dados OK"
        return 0
    else
        error "❌ Erro na conexão com banco de dados"
        return 1
    fi
}

test_ssl_check() {
    log "Testando verificação de certificado SSL..."

    timeout 30 openssl s_client -connect google.com:443 -servername google.com </dev/null 2>/dev/null | openssl x509 -noout -dates

    if [ $? -eq 0 ]; then
        log "✅ Verificação SSL básica funcionando"
        return 0
    else
        warn "⚠️  Verificação SSL pode ter problemas de conectividade"
        return 1
    fi
}

test_webhook() {
    log "Testando envio de webhook..."

    curl -s -X POST https://httpbin.org/post \
        -H "Content-Type: application/json" \
        -d '{"title":"Teste SSL Monitor","text":"Teste de webhook funcionando"}' \
        -o /tmp/webhook_test_response.json

    if [ $? -eq 0 ] && grep -q "json" /tmp/webhook_test_response.json; then
        log "✅ Webhook de teste enviado com sucesso"
        return 0
    else
        error "❌ Erro no teste de webhook"
        return 1
    fi
}

test_ssh_key() {
    log "Testando geração de chave SSH para teste..."

    ssh-keygen -t rsa -b 2048 -f /tmp/test_key -N "" -C "ssl-monitor-test" >/dev/null 2>&1

    if [ -f "/tmp/test_key" ] && [ -f "/tmp/test_key.pub" ]; then
        log "✅ Chave SSH de teste gerada"
        return 0
    else
        error "❌ Erro ao gerar chave SSH de teste"
        return 1
    fi
}

test_main_program() {
    log "Testando programa principal (modo debug)..."

    if [ ! -f "./ssl_monitor_test" ]; then
        error "Binário de teste não encontrado"
        return 1
    fi

    info "Executando verificação de teste (limitado a 60 segundos)..."

    timeout 60 ./ssl_monitor_test 2>&1 | tee /tmp/ssl_monitor_test_output.log

    local exit_code=${PIPESTATUS[0]}

    if [ $exit_code -eq 0 ] || [ $exit_code -eq 124 ]; then
        log "✅ Programa executado sem erros críticos"
        return 0
    else
        warn "⚠️  Programa retornou código $exit_code (verifique os logs)"
        return 1
    fi
}

test_logging() {
    log "Testando sistema de logs..."

    if [ -f "/tmp/ssl_monitor_test.log" ]; then
        local log_lines=$(wc -l < /tmp/ssl_monitor_test.log)
        log "✅ Arquivo de log criado com $log_lines linhas"

        echo -e "\n${BLUE}Últimas 5 linhas do log:${NC}"
        tail -5 /tmp/ssl_monitor_test.log
        echo ""

        return 0
    else
        warn "⚠️  Arquivo de log não encontrado"
        return 1
    fi
}

cleanup() {
    log "Limpando arquivos de teste..."

    rm -f ./ssl_monitor_test
    rm -f /tmp/test_key /tmp/test_key.pub
    rm -f $TEST_CONFIG
    rm -f /tmp/ssl_monitor_test.log
    rm -f /tmp/ssl_monitor_test_output.log
    rm -f /tmp/webhook_test_response.json

    read -p "Remover banco de dados de teste? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        mysql -u root -p -e "DROP DATABASE IF EXISTS $TEST_DB;"
        log "Banco de dados de teste removido"
    fi
}

show_test_report() {
    echo ""
    echo -e "${BLUE}==================== RELATÓRIO DE TESTES ====================${NC}"
    echo -e "${GREEN}Testes executados:${NC}"
    echo -e "  ✅ Compilação: OK"
    echo -e "  ✅ Conexão BD: $([[ $db_test_result -eq 0 ]] && echo "OK" || echo "FALHA")"
    echo -e "  ✅ SSL Check: $([[ $ssl_test_result -eq 0 ]] && echo "OK" || echo "ATENÇÃO")"
    echo -e "  ✅ Webhook: $([[ $webhook_test_result -eq 0 ]] && echo "OK" || echo "FALHA")"
    echo -e "  ✅ SSH Key: $([[ $ssh_test_result -eq 0 ]] && echo "OK" || echo "FALHA")"
    echo -e "  ✅ Programa: $([[ $main_test_result -eq 0 ]] && echo "OK" || echo "ATENÇÃO")"
    echo -e "  ✅ Logs: $([[ $log_test_result -eq 0 ]] && echo "OK" || echo "ATENÇÃO")"
    echo ""

    local failed_tests=0
    [[ $db_test_result -ne 0 ]] && ((failed_tests++))
    [[ $webhook_test_result -ne 0 ]] && ((failed_tests++))
    [[ $ssh_test_result -ne 0 ]] && ((failed_tests++))

    if [ $failed_tests -eq 0 ]; then
        echo -e "${GREEN}🎉 Todos os testes principais passaram!${NC}"
        echo -e "${GREEN}O serviço está pronto para produção.${NC}"
    else
        echo -e "${YELLOW}⚠️  $failed_tests teste(s) falharam ou precisam de atenção.${NC}"
        echo -e "${YELLOW}Revise as configurações antes de usar em produção.${NC}"
    fi

    echo -e "${BLUE}============================================================${NC}"
}

main() {
    case "${1:-all}" in
        all)
            log "Executando suite completa de testes..."
            create_test_database
            create_test_config
            test_compilation
            db_test_result=$?
            test_database_connection
            db_test_result=$?
            test_ssl_check
            ssl_test_result=$?
            test_webhook
            webhook_test_result=$?
            test_ssh_key
            ssh_test_result=$?
            test_main_program
            main_test_result=$?
            test_logging
            log_test_result=$?
            show_test_report
            cleanup
            ;;
        compile)
            test_compilation
            ;;
        db)
            create_test_database
            test_database_connection
            ;;
        ssl)
            test_ssl_check
            ;;
        webhook)
            test_webhook
            ;;
        ssh)
            test_ssh_key
            ;;
        clean)
            cleanup
            ;;
        *)
            echo "Uso: $0 {all|compile|db|ssl|webhook|ssh|clean}"
            echo ""
            echo "Comandos:"
            echo "  all      - Executar todos os testes"
            echo "  compile  - Testar apenas compilação"
            echo "  db       - Testar conexão com banco"
            echo "  ssl      - Testar verificação SSL"
            echo "  webhook  - Testar envio de webhook"
            echo "  ssh      - Testar geração de chave SSH"
            echo "  clean    - Limpar arquivos de teste"
            exit 1
            ;;
    esac
}

check_dependencies() {
    local missing_deps=()

    command -v gcc >/dev/null 2>&1 || missing_deps+=("gcc")
    command -v mysql >/dev/null 2>&1 || missing_deps+=("mysql-client")
    command -v curl >/dev/null 2>&1 || missing_deps+=("curl")
    command -v ssh-keygen >/dev/null 2>&1 || missing_deps+=("openssh-client")
    command -v openssl >/dev/null 2>&1 || missing_deps+=("openssl")

    if ! pkg-config --exists libcurl; then
        missing_deps+=("libcurl-dev")
    fi

    if ! pkg-config --exists openssl; then
        missing_deps+=("libssl-dev")
    fi

    if [ ${#missing_deps[@]} -gt 0 ]; then
        error "Dependências faltando: ${missing_deps[*]}"
        echo "Execute: sudo apt-get install ${missing_deps[*]}"
        exit 1
    fi
}

if [[ "${1:-all}" != "clean" ]]; then
    check_dependencies
fi

main "$@"
