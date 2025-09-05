#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <curl/curl.h>
#include <openssl/ssl.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>
#include <openssl/err.h>
#include <mysql/mysql.h>
#include <json-c/json.h>
#include <libssh2.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>

#define DB_HOST "localhost"
#define DB_USER "ssl_user"
#define DB_PASS "ssl_password"
#define DB_NAME "ssl_monitor"
#define DB_PORT 3306

#define TEAMS_WEBHOOK_URL "https://outlook.office.com/webhook/YOUR_WEBHOOK_URL"

#define SSH_USER "root"
#define SSH_KEYFILE "/path/to/ssh/key"

typedef struct {
    int id;
    char domain[256];
    char server_ip[64];
    char ssh_user[64];
    char ssh_key[512];
} domain_info_t;

typedef struct {
    char *memory;
    size_t size;
} webhook_response_t;

static size_t WriteMemoryCallback(void *contents, size_t size, size_t nmemb, void *userp) {
    size_t realsize = size * nmemb;
    webhook_response_t *mem = (webhook_response_t *)userp;

    char *ptr = realloc(mem->memory, mem->size + realsize + 1);
    if (!ptr) {
        printf("Não foi possível alocar memória (realloc retornou NULL)\n");
        return 0;
    }

    mem->memory = ptr;
    memcpy(&(mem->memory[mem->size]), contents, realsize);
    mem->size += realsize;
    mem->memory[mem->size] = 0;

    return realsize;
}

MYSQL* connect_database() {
    MYSQL *conn = mysql_init(NULL);

    if (conn == NULL) {
        fprintf(stderr, "mysql_init() falhou\n");
        return NULL;
    }

    if (mysql_real_connect(conn, DB_HOST, DB_USER, DB_PASS, DB_NAME, DB_PORT, NULL, 0) == NULL) {
        fprintf(stderr, "mysql_real_connect() falhou: %s\n", mysql_error(conn));
        mysql_close(conn);
        return NULL;
    }

    return conn;
}

int get_domains_from_db(MYSQL *conn, domain_info_t **domains) {
    MYSQL_RES *result;
    MYSQL_ROW row;
    int count = 0;

    if (mysql_query(conn, "SELECT id, domain, server_ip, ssh_user, ssh_key FROM domains WHERE active = 1")) {
        fprintf(stderr, "Erro na query: %s\n", mysql_error(conn));
        return 0;
    }

    result = mysql_store_result(conn);
    if (result == NULL) {
        fprintf(stderr, "mysql_store_result() falhou: %s\n", mysql_error(conn));
        return 0;
    }

    int num_rows = mysql_num_rows(result);
    *domains = malloc(num_rows * sizeof(domain_info_t));

    while ((row = mysql_fetch_row(result))) {
        (*domains)[count].id = atoi(row[0]);
        strcpy((*domains)[count].domain, row[1]);
        strcpy((*domains)[count].server_ip, row[2]);
        strcpy((*domains)[count].ssh_user, row[3]);
        strcpy((*domains)[count].ssh_key, row[4]);
        count++;
    }

    mysql_free_result(result);
    return count;
}

time_t check_ssl_certificate(const char *domain) {
    SSL_CTX *ctx;
    SSL *ssl;
    X509 *cert;
    int sockfd;
    struct sockaddr_in addr;
    struct hostent *host;
    time_t expiry_time = 0;

    SSL_library_init();
    SSL_load_error_strings();
    OpenSSL_add_all_algorithms();

    ctx = SSL_CTX_new(TLS_client_method());
    if (!ctx) {
        fprintf(stderr, "Erro ao criar contexto SSL\n");
        return 0;
    }

    host = gethostbyname(domain);
    if (!host) {
        fprintf(stderr, "Erro ao obter hostname: %s\n", domain);
        SSL_CTX_free(ctx);
        return 0;
    }

    sockfd = socket(AF_INET, SOCK_STREAM, 0);
    if (sockfd < 0) {
        perror("socket");
        SSL_CTX_free(ctx);
        return 0;
    }

    addr.sin_family = AF_INET;
    addr.sin_port = htons(443);
    addr.sin_addr = *((struct in_addr *)host->h_addr);

    if (connect(sockfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("connect");
        close(sockfd);
        SSL_CTX_free(ctx);
        return 0;
    }

    ssl = SSL_new(ctx);
    SSL_set_fd(ssl, sockfd);

    if (SSL_connect(ssl) != 1) {
        fprintf(stderr, "Erro na conexão SSL para %s\n", domain);
        SSL_free(ssl);
        close(sockfd);
        SSL_CTX_free(ctx);
        return 0;
    }

    cert = SSL_get_peer_certificate(ssl);
    if (cert) {
        ASN1_TIME *not_after = X509_get_notAfter(cert);
        struct tm tm_time;

        if (ASN1_TIME_to_tm(not_after, &tm_time)) {
            expiry_time = mktime(&tm_time);
        }

        X509_free(cert);
    }

    SSL_free(ssl);
    close(sockfd);
    SSL_CTX_free(ctx);

    return expiry_time;
}

int send_teams_alert(const char *domain, int days_until_expiry) {
    CURL *curl;
    CURLcode res;
    webhook_response_t chunk;

    chunk.memory = malloc(1);
    chunk.size = 0;

    curl = curl_easy_init();
    if (!curl) {
        free(chunk.memory);
        return 0;
    }

    json_object *root = json_object_new_object();
    json_object *title = json_object_new_string("⚠️ Alerta de Certificado SSL");
    json_object *text = json_object_new_string("");

    char alert_message[1024];
    snprintf(alert_message, sizeof(alert_message),
             "**Certificado SSL expirando em breve!**\n\n"
             "🌐 **Domínio:** %s\n"
             "⏰ **Expira em:** %d dias\n"
             "🔧 **Ação:** Renovação automática será executada\n\n"
             "Por favor, verifique o status da renovação.",
             domain, days_until_expiry);

    json_object_string_set(text, alert_message);
    json_object_object_add(root, "title", title);
    json_object_object_add(root, "text", text);

    const char *json_string = json_object_to_json_string(root);

    curl_easy_setopt(curl, CURLOPT_URL, TEAMS_WEBHOOK_URL);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDS, json_string);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, WriteMemoryCallback);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, (void *)&chunk);

    struct curl_slist *headers = NULL;
    headers = curl_slist_append(headers, "Content-Type: application/json");
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);

    res = curl_easy_perform(curl);

    curl_slist_free_all(headers);
    curl_easy_cleanup(curl);
    json_object_put(root);
    free(chunk.memory);

    return (res == CURLE_OK) ? 1 : 0;
}

int renew_certificate_ssh(const char *domain, const char *server_ip, const char *ssh_user, const char *ssh_key) {
    LIBSSH2_SESSION *session;
    LIBSSH2_CHANNEL *channel;
    int sock, rc;
    struct sockaddr_in sin;
    char command[512];

    rc = libssh2_init(0);
    if (rc != 0) {
        fprintf(stderr, "Erro ao inicializar libssh2: %d\n", rc);
        return 0;
    }

    sock = socket(AF_INET, SOCK_STREAM, 0);

    sin.sin_family = AF_INET;
    sin.sin_port = htons(22);
    sin.sin_addr.s_addr = inet_addr(server_ip);

    if (connect(sock, (struct sockaddr*)(&sin), sizeof(struct sockaddr_in)) != 0) {
        fprintf(stderr, "Erro ao conectar via SSH para %s\n", server_ip);
        close(sock);
        return 0;
    }

    session = libssh2_session_init();
    if (!session) {
        close(sock);
        return 0;
    }

    rc = libssh2_session_handshake(session, sock);
    if (rc) {
        fprintf(stderr, "Erro no handshake SSH: %d\n", rc);
        libssh2_session_free(session);
        close(sock);
        return 0;
    }

    rc = libssh2_userauth_publickey_fromfile(session, ssh_user, NULL, ssh_key, NULL);
    if (rc) {
        fprintf(stderr, "Erro na autenticação SSH: %d\n", rc);
        libssh2_session_free(session);
        close(sock);
        return 0;
    }

    channel = libssh2_channel_open_session(session);
    if (!channel) {
        fprintf(stderr, "Erro ao abrir canal SSH\n");
        libssh2_session_free(session);
        close(sock);
        return 0;
    }

    snprintf(command, sizeof(command), "certbot renew --cert-name %s --force-renewal", domain);

    rc = libssh2_channel_exec(channel, command);
    if (rc) {
        fprintf(stderr, "Erro ao executar comando certbot: %d\n", rc);
        libssh2_channel_free(channel);
        libssh2_session_free(session);
        close(sock);
        return 0;
    }

    char buffer[1024];
    while (1) {
        int bytes = libssh2_channel_read(channel, buffer, sizeof(buffer));
        if (bytes <= 0) break;
        buffer[bytes] = '\0';
        printf("Certbot output: %s", buffer);
    }

    libssh2_channel_free(channel);
    libssh2_session_disconnect(session, "Bye");
    libssh2_session_free(session);
    close(sock);

    return 1;
}

void monitor_ssl_certificates() {
    MYSQL *conn;
    domain_info_t *domains;
    int domain_count, i;
    time_t current_time, expiry_time;
    double days_until_expiry;

    printf("Iniciando verificação de certificados SSL...\n");

    conn = connect_database();
    if (!conn) {
        fprintf(stderr, "Erro ao conectar ao banco de dados\n");
        return;
    }

    domain_count = get_domains_from_db(conn, &domains);
    printf("Encontrados %d domínios para verificar\n", domain_count);

    current_time = time(NULL);

    for (i = 0; i < domain_count; i++) {
        printf("Verificando certificado para: %s\n", domains[i].domain);

        expiry_time = check_ssl_certificate(domains[i].domain);
        if (expiry_time == 0) {
            printf("Erro ao verificar certificado para %s\n", domains[i].domain);
            continue;
        }

        days_until_expiry = difftime(expiry_time, current_time) / (24 * 3600);

        printf("Certificado de %s expira em %.1f dias\n", domains[i].domain, days_until_expiry);

        if (days_until_expiry <= 14) {
            printf("⚠️  Certificado expirando em breve! Enviando alerta...\n");

            if (send_teams_alert(domains[i].domain, (int)days_until_expiry)) {
                printf("✅ Alerta enviado com sucesso\n");
            } else {
                printf("❌ Erro ao enviar alerta\n");
            }

            printf("🔄 Iniciando renovação do certificado...\n");
            if (renew_certificate_ssh(domains[i].domain, domains[i].server_ip,
                                    domains[i].ssh_user, domains[i].ssh_key)) {
                printf("✅ Certificado renovado com sucesso\n");
            } else {
                printf("❌ Erro ao renovar certificado\n");
            }
        }

        sleep(2);
    }

    free(domains);
    mysql_close(conn);
    printf("Verificação concluída!\n");
}

int main(int argc, char *argv[]) {
    curl_global_init(CURL_GLOBAL_DEFAULT);

    printf("🔐 SSL Certificate Monitor Service\n");
    printf("==================================\n\n");

    monitor_ssl_certificates();

    curl_global_cleanup();

    return 0;
}
