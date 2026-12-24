module Sources
  class Backend
    class << self
      def droplet? = true

      def locations(subdomain)
        { "/": nil }
          .merge(subdomain.fetch(:uploadLimits, {}))
          .map { |path, limit| proxy_location(path, limit.present? ? "client_max_body_size #{limit};" : "") }
          .join("\n")
      end

      def proxy_location(path, directives = "")
        <<~TEXT
          location #{path} {
            #{[ directives, "proxy_pass http://127.0.0.1:3000;" ].select(&:present?).join("\n  ")}
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-Host $host;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Request-Id $request_id;
          }
        TEXT
      end
    end
  end
end
