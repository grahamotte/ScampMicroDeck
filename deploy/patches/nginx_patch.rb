class NginxPatch < BasePatch
  class << self
    def always
      Instance.install_package("nginx")
      Project.nginx_packages.each { |package| Cmd.ssh("sudo apt-get install -y ?", package) }
      Project.nginx_files.each do |path, content|
        Cmd.ssh("sudo mkdir -p ?", File.dirname(path))
        Cmd.ssh_write(path, content, sudo: true)
      end
      Cmd.ssh_write('/etc/nginx/nginx.conf', nginx_config, sudo: true)
      Instance.restart_service("nginx")
    end

    private

    def nginx_config
      <<~TEXT
        #{[ modules_include, "worker_processes 2;" ].select(&:present?).join("\n")}
        error_log syslog:server=unix:/dev/log,tag=nginx,nohostname warn;

        events {
          worker_connections 1024;
        }

        http {
          types_hash_max_size 4096;
          server_names_hash_bucket_size 128;
          include mime.types;
          default_type application/octet-stream;
          sendfile on;
          keepalive_timeout 65;
          gzip on;
          gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript image/svg+xml;
          gzip_vary on;
          log_format journal escape=json '{"status":$status,"method":"$request_method","host":"$host","path":"$uri","ip":"$remote_addr","ua":"$http_user_agent","bytes":$body_bytes_sent,"duration":$request_time,"request_id":"$request_id"}';
          access_log syslog:server=unix:/dev/log,tag=nginx_access,severity=info,nohostname journal;

          server {
            listen 127.0.0.1:80;
            listen [::1]:80;

            location /nginx_status {
              stub_status on;
              access_log off;
              allow 127.0.0.1;
              deny all;
            }
          }

          server {
            listen 80 default_server;
            listen [::]:80 default_server;
            listen 443 ssl default_server;
            http2 on;
            ssl_reject_handshake on;
            return 444;
          }

          server {
            listen 80;
            listen [::]:80;
            server_name #{Subdomains.domains.join(" ")};
            return 301 https://$host$request_uri;
          }

          #{[ Project.nginx_http, subdomain_servers ].select(&:present?).join("\n")}
        }
      TEXT
    end

    def modules_include
      "include /etc/nginx/modules-enabled/*.conf;" if Project.nginx_packages.present?
    end

    def subdomain_servers
      Subdomains.droplet.map do |subdomain|
        <<~TEXT
          server {
            server_name #{Subdomains.domains(subdomain).join(" ")};
            listen 443 ssl;
            http2 on;
            include /etc/letsencrypt/options-ssl-nginx.conf;
            ssl_certificate /etc/letsencrypt/live/#{Constants.domain}/fullchain.pem;
            ssl_certificate_key /etc/letsencrypt/live/#{Constants.domain}/privkey.pem;
            ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;
            ssl_stapling on;
            ssl_stapling_verify on;

            #{[ Project.nginx_server(subdomain), Subdomains.source(subdomain).locations(subdomain) ].select(&:present?).join("\n")}
          }
        TEXT
      end.join("\n")
    end
  end
end
