class BaseProject
  class << self
    def patches = []

    def install_app; end

    def nginx_packages = []

    def nginx_files = {}

    def nginx_http = ""

    def nginx_server(_subdomain) = ""

    def services = []
  end
end
