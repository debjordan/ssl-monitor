-- Schema para o banco de dados SSL Monitor
-- Execute este script no MySQL para criar as tabelas necessárias

CREATE DATABASE IF NOT EXISTS ssl_monitor;
USE ssl_monitor;

-- Tabela para armazenar informações dos domínios
CREATE TABLE IF NOT EXISTS domains (
    id INT AUTO_INCREMENT PRIMARY KEY,
    domain VARCHAR(255) NOT NULL UNIQUE,
    server_ip VARCHAR(45) NOT NULL,
    ssh_user VARCHAR(64) NOT NULL DEFAULT 'root',
    ssh_key VARCHAR(512) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    INDEX idx_active (active),
    INDEX idx_domain (domain)
);

-- Tabela para log de verificações
CREATE TABLE IF NOT EXISTS ssl_checks (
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
    FOREIGN KEY (domain_id) REFERENCES domains(id) ON DELETE CASCADE,
    INDEX idx_domain_date (domain_id, check_date),
    INDEX idx_status (status),
    INDEX idx_expiry (days_until_expiry)
);

-- Tabela para configurações do sistema
CREATE TABLE IF NOT EXISTS system_config (
    id INT AUTO_INCREMENT PRIMARY KEY,
    config_key VARCHAR(100) NOT NULL UNIQUE,
    config_value TEXT NOT NULL,
    description TEXT,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

-- Inserir configurações padrão
INSERT INTO system_config (config_key, config_value, description) VALUES
('teams_webhook_url', 'https://outlook.office.com/webhook/YOUR_WEBHOOK_URL', 'URL do webhook do Microsoft Teams'),
('alert_threshold_days', '14', 'Número de dias antes da expiração para enviar alerta'),
('check_interval_minutes', '60', 'Intervalo entre verificações em minutos'),
('max_renewal_attempts', '3', 'Número máximo de tentativas de renovação'),
('enable_auto_renewal', '1', 'Habilitar renovação automática (1=sim, 0=não)')
ON DUPLICATE KEY UPDATE config_value=VALUES(config_value);

-- Criar usuário para a aplicação
CREATE USER IF NOT EXISTS 'ssl_user'@'localhost' IDENTIFIED BY 'ssl_password_change_me';
GRANT SELECT, INSERT, UPDATE ON ssl_monitor.* TO 'ssl_user'@'localhost';
FLUSH PRIVILEGES;

-- Inserir dados de exemplo
INSERT INTO domains (domain, server_ip, ssh_user, ssh_key) VALUES
('exemplo.com.br', '192.168.1.100', 'root', '/path/to/ssh/key'),
('api.exemplo.com.br', '192.168.1.101', 'ubuntu', '/path/to/ssh/key2'),
('www.exemplo.com.br', '192.168.1.100', 'root', '/path/to/ssh/key')
ON DUPLICATE KEY UPDATE domain=VALUES(domain);

-- View para relatório de status
CREATE OR REPLACE VIEW ssl_status_report AS
SELECT
    d.id,
    d.domain,
    d.server_ip,
    d.active,
    sc.check_date as last_check,
    sc.expiry_date,
    sc.days_until_expiry,
    sc.status as last_status,
    sc.alert_sent,
    sc.renewal_attempted,
    sc.renewal_success,
    CASE
        WHEN sc.days_until_expiry <= 0 THEN 'EXPIRED'
        WHEN sc.days_until_expiry <= 7 THEN 'CRITICAL'
        WHEN sc.days_until_expiry <= 14 THEN 'WARNING'
        WHEN sc.days_until_expiry <= 30 THEN 'ATTENTION'
        ELSE 'OK'
    END as priority_level
FROM domains d
LEFT JOIN ssl_checks sc ON d.id = sc.domain_id
    AND sc.id = (
        SELECT MAX(sc2.id)
        FROM ssl_checks sc2
        WHERE sc2.domain_id = d.id
    )
WHERE d.active = 1
ORDER BY sc.days_until_expiry ASC, d.domain;

-- Stored procedure para limpeza de logs antigos
DELIMITER //
CREATE PROCEDURE CleanOldLogs()
BEGIN
    -- Manter apenas os últimos 30 dias de logs
    DELETE FROM ssl_checks
    WHERE check_date < DATE_SUB(NOW(), INTERVAL 30 DAY);

    -- Informar quantos registros foram removidos
    SELECT ROW_COUNT() as deleted_records;
END //
DELIMITER ;

-- Event para limpeza automática (executar diariamente)
CREATE EVENT IF NOT EXISTS daily_log_cleanup
ON SCHEDULE EVERY 1 DAY
STARTS CURRENT_TIMESTAMP
DO CALL CleanOldLogs();

-- Mostrar estrutura criada
SHOW TABLES;
SELECT * FROM system_config;
SELECT * FROM ssl_status_report;
