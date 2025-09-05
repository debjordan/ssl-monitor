#ifndef CONFIG_H
#define CONFIG_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    char db_host[256];
    char db_user[64];
    char db_pass[256];
    char db_name[64];
    int db_port;
    char teams_webhook[512];
    int check_interval;
    int alert_threshold_days;
    int max_renewal_attempts;
    int enable_auto_renewal;
    char log_file[512];
    char log_level[16];
} config_t;

extern config_t g_config;

int load_config(const char *config_file);
void print_config(void);
const char* get_config_value(const char *key, const char *default_value);
int get_config_int(const char *key, int default_value);

int load_config(const char *config_file) {
    FILE *fp;
    char line[1024];
    char key[256], value[512];

    strcpy(g_config.db_host, "localhost");
    strcpy(g_config.db_user, "ssl_user");
    strcpy(g_config.db_pass, "ssl_password");
    strcpy(g_config.db_name, "ssl_monitor");
    g_config.db_port = 3306;
    strcpy(g_config.teams_webhook, "");
    g_config.check_interval = 3600;
    g_config.alert_threshold_days = 14;
    g_config.max_renewal_attempts = 3;
    g_config.enable_auto_renewal = 1;
    strcpy(g_config.log_file, "/var/log/ssl-monitor/ssl_monitor.log");
    strcpy(g_config.log_level, "info");

    if (!config_file) {
        config_file = "/etc/ssl-monitor/config.conf";
    }

    fp = fopen(config_file, "r");
    if (!fp) {
        fprintf(stderr, "Aviso: Não foi possível abrir %s, usando valores padrão\n", config_file);
        return 0;
    }

    while (fgets(line, sizeof(line), fp)) {
        if (line[0] == '#' || line[0] == '\n' || line[0] == '\0') {
            continue;
        }

        if (sscanf(line, "%255[^=]=%511[^\n]", key, value) == 2) {
            char *key_trimmed = key;
            char *value_trimmed = value;

            while (*key_trimmed == ' ' || *key_trimmed == '\t') key_trimmed++;
            char *key_end = key_trimmed + strlen(key_trimmed) - 1;
            while (key_end > key_trimmed && (*key_end == ' ' || *key_end == '\t')) {
                *key_end = '\0';
                key_end--;
            }

            while (*value_trimmed == ' ' || *value_trimmed == '\t') value_trimmed++;
            char *value_end = value_trimmed + strlen(value_trimmed) - 1;
            while (value_end > value_trimmed && (*value_end == ' ' || *value_end == '\t' || *value_end == '\n')) {
                *value_end = '\0';
                value_end--;
            }

            if (strcmp(key_trimmed, "DB_HOST") == 0) {
                strcpy(g_config.db_host, value_trimmed);
            } else if (strcmp(key_trimmed, "DB_USER") == 0) {
                strcpy(g_config.db_user, value_trimmed);
            } else if (strcmp(key_trimmed, "DB_PASS") == 0) {
                strcpy(g_config.db_pass, value_trimmed);
            } else if (strcmp(key_trimmed, "DB_NAME") == 0) {
                strcpy(g_config.db_name, value_trimmed);
            } else if (strcmp(key_trimmed, "DB_PORT") == 0) {
                g_config.db_port = atoi(value_trimmed);
            } else if (strcmp(key_trimmed, "TEAMS_WEBHOOK_URL") == 0) {
                strcpy(g_config.teams_webhook, value_trimmed);
            } else if (strcmp(key_trimmed, "CHECK_INTERVAL") == 0) {
                g_config.check_interval = atoi(value_trimmed);
            } else if (strcmp(key_trimmed, "ALERT_THRESHOLD_DAYS") == 0) {
                g_config.alert_threshold_days = atoi(value_trimmed);
            } else if (strcmp(key_trimmed, "MAX_RENEWAL_ATTEMPTS") == 0) {
                g_config.max_renewal_attempts = atoi(value_trimmed);
            } else if (strcmp(key_trimmed, "ENABLE_AUTO_RENEWAL") == 0) {
                g_config.enable_auto_renewal = atoi(value_trimmed);
            } else if (strcmp(key_trimmed, "LOG_FILE") == 0) {
                strcpy(g_config.log_file, value_trimmed);
            } else if (strcmp(key_trimmed, "LOG_LEVEL") == 0) {
                strcpy(g_config.log_level, value_trimmed);
            }
        }
    }

    fclose(fp);
    return 1;
}

void print_config(void) {
    printf("=== Configuração SSL Monitor ===\n");
    printf("DB Host: %s:%d\n", g_config.db_host, g_config.db_port);
    printf("DB Name: %s\n", g_config.db_name);
    printf("DB User: %s\n", g_config.db_user);
    printf("Teams Webhook: %s\n", strlen(g_config.teams_webhook) > 0 ? "Configurado" : "NÃO CONFIGURADO");
    printf("Intervalo de verificação: %d segundos\n", g_config.check_interval);
    printf("Limite de alerta: %d dias\n", g_config.alert_threshold_days);
    printf("Renovação automática: %s\n", g_config.enable_auto_renewal ? "Ativada" : "Desativada");
    printf("Arquivo de log: %s\n", g_config.log_file);
    printf("Nível de log: %s\n", g_config.log_level);
    printf("===============================\n\n");
}

config_t g_config;

#endif
