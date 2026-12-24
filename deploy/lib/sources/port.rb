module Sources
  class Port
    class << self
      def droplet? = true

      def locations(subdomain)
        proxy_location("/", subdomain)
      end

      def proxy_location(path, subdomain, directives = "")
        <<~TEXT
          location #{path} {
            #{[ directives, "proxy_pass http://127.0.0.1:#{subdomain.fetch(:port)};" ].select(&:present?).join("\n  ")}
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_set_header X-Forwarded-Host $host;
            proxy_http_version 1.1;
            proxy_set_header Upgrade $http_upgrade;
            proxy_set_header Connection "upgrade";
            proxy_buffering off;
            client_max_body_size 0;
          }
        TEXT
      end
    end
  end
end
