require_relative "../test_helper"

class NginxPatchTest < Minitest::Test
  def test_nginx_config
    config = NginxPatch.send(:nginx_config)

    assert_includes config, "server_name app.example.com hc.example.com api.example.com jobs.example.com;"
    assert_includes config, "root /var/www/example.com/frontend/dist/app"
    assert_includes config, "root /var/www/example.com/frontend/dist/hc"
    refute_includes config, "location /api/"
    assert_includes config, 'location ~ ^/(apple-touch-icon[^/]*\\.png|favicon[^/]*\\.(ico|png))$'
    refute_match(/\s(www\.)?example\.com[\s;]/, config)
    assert_includes config, "server_name api.example.com;"
    assert_includes config, "server_name jobs.example.com;"
    assert_equal [ "http://127.0.0.1:3000" ] * 2, config.scan(/proxy_pass ([^;]+);/).flatten
    assert_equal [ "proxy_set_header X-Request-Id $request_id;" ] * 2, config.scan(/proxy_set_header X-Request-Id [^;]+;/)
  end

  def test_rejects_unknown_hosts
    config = NginxPatch.send(:nginx_config)

    assert_match(/server \{\s+listen 80 default_server;\s+listen \[::\]:80 default_server;\s+listen 443 ssl default_server;\s+http2 on;\s+ssl_reject_handshake on;\s+return 444;\s+\}/, config)
    assert_equal 3, config.scan("default_server").size
  end

  def test_enables_http2_with_its_own_directive
    config = NginxPatch.send(:nginx_config)
    servers = config.scan(/listen 443 ssl( default_server)?;\s+http2 on;/).size

    assert_operator servers, :>, 0
    assert_equal servers, config.scan("listen 443").size
    refute_match(/listen [^;]*http2/, config)
  end

  def test_logs_to_journal
    config = NginxPatch.send(:nginx_config)

    assert_includes config, "error_log syslog:server=unix:/dev/log,tag=nginx,nohostname warn;"
    assert_includes config, "access_log syslog:server=unix:/dev/log,tag=nginx_access,severity=info,nohostname journal;"
    assert_includes config, '"status":$status,"method":"$request_method","host":"$host","path":"$uri"'
    assert_includes config, '"ip":"$remote_addr","ua":"$http_user_agent","bytes":$body_bytes_sent,"duration":$request_time,"request_id":"$request_id"'
    assert_includes config, "log_format journal escape=json"
    refute_includes config, "/var/log/nginx"
    assert_match(/location \/nginx_status \{\s+stub_status on;\s+access_log off;/, config)
  end

  def test_always
    commands = []
    definition = nil
    Cmd.stubs(:ssh).with do |command, *|
      commands << command
      command != "which nginx" && !command.start_with?("systemctl show")
    end.returns("")
    Cmd.expects(:ssh).with("which nginx").returns("/usr/sbin/nginx")
    Cmd.expects(:ssh).with(regexp_matches(/\Asystemctl show/))
      .returns("LoadState=loaded\nActiveState=active\nFreezerState=running\n")
    Cmd.expects(:ssh_write).with do |path, content, sudo:|
      definition = content
      path == "/etc/nginx/nginx.conf" && sudo
    end

    NginxPatch.always

    assert_includes definition, "worker_processes 2"
    assert_equal [ "http://127.0.0.1:3000" ] * 2, definition.scan(/proxy_pass ([^;]+);/).flatten
    assert_includes commands, "sudo systemctl stop nginx.service"
    assert_includes commands, "sudo systemctl start nginx.service"
  end
  def test_project_directives
    use_project(
      Class.new(BaseProject) do
        define_singleton_method(:nginx_packages) { [ "libnginx-mod-http-js" ] }
        define_singleton_method(:nginx_http) { "log_format audit '$status';" }
        define_singleton_method(:nginx_server) { |subdomain| subdomain[:name] == "api" ? "client_body_buffer_size 1m;" : "" }
      end,
    )

    config = NginxPatch.send(:nginx_config)

    assert config.start_with?("include /etc/nginx/modules-enabled/*.conf;\nworker_processes 2;\n")
    assert_equal 1, config.scan("log_format audit '$status';").size
    assert_operator config.index("log_format audit"), :<, config.index("server_name app.example.com;")
    assert_equal 1, config.scan("client_body_buffer_size 1m;").size
    api = config[config.index("server_name api.example.com;")...config.index("server_name jobs.example.com;")]
    assert_match(/ssl_stapling_verify on;\s+client_body_buffer_size 1m;\s+location \/ \{/, api)
  end

  def test_stub_project_adds_nothing
    config = NginxPatch.send(:nginx_config)

    assert config.start_with?("worker_processes 2;\n")
    refute_includes config, "modules-enabled"
  end

  def test_always_installs_project_packages_and_files
    steps = []
    use_project(
      Class.new(BaseProject) do
        define_singleton_method(:nginx_packages) { [ "libnginx-mod-http-js" ] }
        define_singleton_method(:nginx_files) { { "/etc/nginx/njs/audit.js" => "export default {};" } }
      end,
    )
    Cmd.stubs(:ssh).with { |*args| steps << args; true }
      .returns("LoadState=loaded\nActiveState=active\nFreezerState=running\n")
    Cmd.stubs(:ssh_write).with { |path, content, sudo:| steps << [ path, content, sudo ]; true }

    NginxPatch.always

    package = steps.index([ "sudo apt-get install -y ?", "libnginx-mod-http-js" ])
    directory = steps.index([ "sudo mkdir -p ?", "/etc/nginx/njs" ])
    file = steps.index([ "/etc/nginx/njs/audit.js", "export default {};", true ])
    config = steps.index { |step| step.first == "/etc/nginx/nginx.conf" }
    restart = steps.index([ "sudo systemctl start nginx.service" ])
    order = [ package, directory, file, config, restart ]
    refute_includes order, nil
    assert_equal order.sort, order
  end
end
