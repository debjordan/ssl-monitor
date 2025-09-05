# SSL Certificate Monitor Service

Um serviço robusto em C para monitoramento automático e renovação de certificados SSL/TLS.

## 🚀 Características

- **Monitoramento Automático**: Verifica certificados SSL diretamente dos domínios
- **Integração com Banco de Dados**: Armazena informações dos domínios no MySQL
- **Alertas Microsoft Teams**: Notificações automáticas quando certificados estão próximos do vencimento
- **Renovação Automática**: Executa comandos Certbot via SSH para renovar certificados
- **Logs Detalhados**: Sistema completo de logging com rotação automática
- **Serviço Systemd**: Execução como daemon do sistema
- **Configuração Flexível**: Arquivo de configuração centralizado

## 📋 Requisitos

### Dependências do Sistema
- **Sistema Operacional**: Ubuntu 18.04+, Debian 10+, CentOS 7+, ou RHEL 7+
- **Compilador**: GCC com suporte a C99
- **Banco de Dados**: MySQL 5.7+ ou MariaDB 10.2+

### Bibliotecas de Desenvolvimento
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

## 🛠️ Instalação

### Método 1: Instalação Automática
```bash
# Clonar ou baixar os arquivos
git clone <repository-url>
cd ssl-monitor

# Executar script de instalação
sudo ./install.sh install
```

### Método 2: Instalação Manual
```bash
# 1. Compilar o programa
make

# 2. Instalar dependências
make install-deps

# 3. Instalar o serviço
sudo make install
```

## ⚙️ Configuração

### 1. Banco de Dados

Executar o script SQL para criar as tabelas:
```bash
mysql -u root -p < database_schema.sql
```

Alterar a senha do usuário SSL:
```sql
ALTER USER 'ssl_user'@'localhost' IDENTIFIED BY '****';
```

### 2. Arquivo de Configuração

Editar `/etc/ssl-monitor/config.conf`:
```ini
# Banco de dados
DB_HOST=localhost
DB_USER=ssl_user
DB_PASS=****
DB_NAME=ssl_monitor
DB_PORT=3306

# Teams Webhook
TEAMS_WEBHOOK_URL=https://outlook.office.com/webhook/SEU_WEBHOOK_URL

# Configurações de monitoramento
CHECK_INTERVAL=3600          # Intervalo em segundos (1 hora)
ALERT_THRESHOLD_DAYS=14      # Alertar quando restam X dias
MAX_RENEWAL_ATTEMPTS=3       # Tentativas máximas de renovação
ENABLE_AUTO_RENEWAL=1        # 1=ativo, 0=desativo

# Logs
LOG_LEVEL=info
LOG_FILE=/var/log/ssl-monitor/ssl_monitor.log
```

### 3. Configurar Webhook do Microsoft Teams

1. No Teams, vá para o canal desejado
2. Clique nos três pontos (...) → Connectors
3. Procure por "Incoming Webhook" e configure
4. Copie a URL gerada para o arquivo de configuração

### 4. Configurar Chaves SSH

```bash
# Gerar chave SSH para o usuário ssl-monitor
sudo -u ssl-monitor ssh-keygen -t rsa -b 4096 -f /var/lib/ssl-monitor/.ssh/id_rsa

# Copiar a chave pública para os servidores
ssh-copy-id -i /var/lib/ssl-monitor/.ssh/id_rsa.pub user@servidor.com
```

### 5. Adicionar Domínios

```sql
INSERT INTO domains (domain, server_ip, ssh_user, ssh_key) VALUES
('exemplo.com', '192.168.1.100', 'root', '/var/lib/ssl-monitor/.ssh/id_rsa'),
('api.exemplo.com', '192.168.1.101', 'ubuntu', '/var/lib/ssl-monitor/.ssh/id_rsa');
```

## 🔧 Uso

### Gerenciar o Serviço
```bash
# Iniciar o serviço
sudo systemctl start ssl_monitor

# Parar o serviço
sudo systemctl stop ssl_monitor

# Reiniciar o serviço
sudo systemctl restart ssl_monitor

# Ver status
sudo systemctl status ssl_monitor

# Habilitar inicialização automática
sudo systemctl enable ssl_monitor
```

### Monitorar Logs
```bash
# Ver logs em tempo real
sudo journalctl -u ssl_monitor -f

# Ver logs dos últimos 100 linhas
sudo journalctl -u ssl_monitor -n 100

# Ver logs do arquivo específico
sudo tail -f /var/log/ssl-monitor/ssl_monitor.log
```

### Executar Manualmente (Debug)
```bash
# Executar uma verificação manual
sudo -u ssl-monitor /usr/local/bin/ssl_monitor

# Executar com configuração específica
sudo -u ssl-monitor SSL_MONITOR_CONFIG=/path/to/config.conf /usr/local/bin/ssl_monitor
```

## 📊 Monitoramento e Relatórios

### Consultas Úteis SQL

```sql
-- Ver status de todos os domínios
SELECT * FROM ssl_status_report;

-- Ver domínios próximos do vencimento
SELECT domain, days_until_expiry, expiry_date
FROM ssl_status_report
WHERE days_until_expiry <= 30
ORDER BY days_until_expiry;

-- Ver histórico de verificações
SELECT d.domain, sc.check_date, sc.days_until_expiry, sc.status
FROM domains d
JOIN ssl_checks sc ON d.id = sc.domain_id
WHERE d.domain = 'exemplo.com'
ORDER BY sc.check_date DESC
LIMIT 10;

-- Ver estatísticas gerais
SELECT
    COUNT(*) as total_domains,
    SUM(CASE WHEN days_until_expiry <= 7 THEN 1 ELSE 0 END) as critical,
    SUM(CASE WHEN days_until_expiry BETWEEN 8 AND 14 THEN 1 ELSE 0 END) as warning,
    SUM(CASE WHEN days_until_expiry BETWEEN 15 AND 30 THEN 1 ELSE 0 END) as attention
FROM ssl_status_report;
```

### Dashboard Simples (Opcional)

Criar um script para dashboard em HTML:
```bash
#!/bin/bash
# dashboard.sh - Gerar relatório HTML simples

mysql -u ssl_user -p ssl_monitor -H -e "
SELECT
    domain as 'Domínio',
    CASE
        WHEN days_until_expiry <= 0 THEN 'EXPIRADO'
        WHEN days_until_expiry <= 7 THEN 'CRÍTICO'
        WHEN days_until_expiry <= 14 THEN 'ALERTA'
        WHEN days_until_expiry <= 30 THEN 'ATENÇÃO'
        ELSE 'OK'
    END as 'Status',
    days_until_expiry as 'Dias Restantes',
    expiry_date as 'Data de Expiração',
    last_check as 'Última Verificação'
FROM ssl_status_report
ORDER BY days_until_expiry;
" > /var/www/html/ssl-report.html
```

## 🧪 Testes

Execute os testes automatizados:
```bash
# Executar todos os testes
./test.sh all

# Executar testes específicos
./test.sh compile    # Teste de compilação
./test.sh db         # Teste de banco de dados
./test.sh ssl        # Teste de verificação SSL
./test.sh webhook    # Teste de webhook
```

## 🔒 Segurança

### Recomendações de Segurança

1. **Permissões de Arquivo**:
   ```bash
   sudo chmod 600 /etc/ssl-monitor/config.conf
   sudo chmod 600 /var/lib/ssl-monitor/.ssh/id_rsa
   ```

2. **Usuário Dedicado**: O serviço executa como usuário `ssl-monitor` com privilégios mínimos

3. **Chaves SSH**: Use chaves SSH dedicadas apenas para renovação de certificados

4. **Webhook**: Use HTTPS para webhooks do Teams

5. **Banco de Dados**: Configure conexões SSL para MySQL em produção

### Firewall
```bash
# Permitir conexões de saída HTTPS (443)
sudo ufw allow out 443/tcp

# Permitir conexões SSH para servidores remotos
sudo ufw allow out 22/tcp
```

## 📝 Estrutura de Arquivos

```
/usr/local/bin/ssl_monitor              # Binário principal
/etc/ssl-monitor/
    ├── config.conf                     # Configuração principal
/var/lib/ssl-monitor/
    ├── .ssh/
    │   ├── id_rsa                      # Chave privada SSH
    │   └── id_rsa.pub                  # Chave pública SSH
/var/log/ssl-monitor/
    ├── ssl_monitor.log                 # Log principal
    └── ssl_monitor.log.1               # Logs rotacionados
/etc/systemd/system/ssl_monitor.service # Arquivo de serviço
/etc/logrotate.d/ssl-monitor            # Configuração logrotate
```

## 🐛 Troubleshooting

### Problemas Comuns

1. **Erro de Compilação**:
   ```bash
   # Verificar dependências
   ./test.sh compile

   # Instalar dependências faltando
   make install-deps
   ```

2. **Erro de Conexão com Banco**:
   ```bash
   # Testar conexão manualmente
   mysql -u ssl_user -p ssl_monitor -e "SELECT 1;"

   # Verificar configurações
   grep DB_ /etc/ssl-monitor/config.conf
   ```

3. **Erro de Verificação SSL**:
   ```bash
   # Testar manualmente
   openssl s_client -connect exemplo.com:443 -servername exemplo.com

   # Verificar conectividade
   curl -I https://exemplo.com
   ```

4. **Webhook não Funciona**:
   ```bash
   # Testar webhook manualmente
   curl -X POST "SEU_WEBHOOK_URL" \
        -H "Content-Type: application/json" \
        -d '{"text":"Teste"}'
   ```

5. **SSH não Conecta**:
   ```bash
   # Testar conexão SSH
   sudo -u ssl-monitor ssh -i /var/lib/ssl-monitor/.ssh/id_rsa user@servidor

   # Verificar permissões da chave
   ls -la /var/lib/ssl-monitor/.ssh/
   ```

### Logs de Debug

Para ativar logs detalhados:
```bash
# Alterar nível de log no config.conf
LOG_LEVEL=debug

# Reiniciar serviço
sudo systemctl restart ssl_monitor

# Acompanhar logs
sudo journalctl -u ssl_monitor -f
```

## 📚 Referências

- [OpenSSL Documentation](https://www.openssl.org/docs/)
- [libcurl Documentation](https://curl.se/libcurl/)
- [MySQL C API](https://dev.mysql.com/doc/c-api/8.0/en/)
- [libssh2 Documentation](https://www.libssh2.org/)
- [Certbot Documentation](https://certbot.eff.org/docs/)


## ✨ Changelog

### v1.0.0 (2025-01-XX)
- ✨ Versão inicial
- 🔐 Verificação automática de certificados SSL
- 📧 Alertas via Microsoft Teams
- 🔄 Renovação automática via Certbot
- 📊 Sistema de logs e relatórios
- 🛡️ Execução como serviço systemd

---

**Desenvolvido com ❤️ para automatizar o gerenciamento de certificados SSL**
