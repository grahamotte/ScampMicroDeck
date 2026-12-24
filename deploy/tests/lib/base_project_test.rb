require_relative "../test_helper"

class BaseProjectTest < Minitest::Test
  def teardown
    Sources::Website.checkout = nil
    super
  end

  def test_defaults_add_nothing
    assert_equal [], BaseProject.patches
    assert_nil BaseProject.install_app
    assert_equal [], BaseProject.nginx_packages
    assert_equal({}, BaseProject.nginx_files)
    assert_equal "", BaseProject.nginx_http
    assert_equal "", BaseProject.nginx_server(name: "api")
    assert_equal [], BaseProject.services
  end

  def test_project_file_extends_the_defaults
    assert_equal BaseProject, DeployTestMethods::PROJECT.superclass
  end

  def test_deploy_runs_project_patches_between_nginx_and_app
    stub_droplet
    use_project(
      Class.new(BaseProject) do
        define_singleton_method(:patches) do
          %w[first second].map { |name| Class.new(BasePatch) { define_singleton_method(:name) { name }; define_singleton_method(:always) { Cmd.ssh("patch #{name}") } } }
        end
      end,
    )

    capture_io { load File.join(Constants.local_root, "deploy", "deploy.rb"), true }

    order = [
      @commands.rindex("sudo systemctl start nginx.service"),
      @commands.index("patch first"),
      @commands.index("patch second"),
      @commands.index("sudo systemctl stop api.service"),
    ]
    refute_includes order, nil
    assert_equal order.sort, order
  end

  def test_status_lists_project_services_after_the_default_ones
    stub_droplet
    use_project(Class.new(BaseProject) { define_singleton_method(:services) { [ "media" ] } })

    output, = capture_io { load File.join(Constants.local_root, "deploy", "status.rb"), true }

    assert_equal %w[api job nginx postgresql media], output[/Services.*?System Info/m].scan(/^  (\w+):/).flatten
    assert @commands.any? { |command| command.start_with?("systemctl show") && command.end_with?(" media.service") }
  end

  private

  def stub_droplet
    @commands = []
    Sources::Website.checkout = File.join(@deploy_test_dir, "website")
    FileUtils.mkdir_p(Sources::Website.root)
    Cmd.stubs(:local).returns("sha")
    Cmd.stubs(:ssh_write)
    Cmd.stubs(:ssh).with { |command, *| @commands << command; true }.returns("a 1 2 3 4\n1 2 3 4 5\n")
    Cmd.stubs(:ssh).with { |command, *| command.start_with?("systemctl show") && (@commands << command) }
      .returns("LoadState=loaded\nActiveState=active\nFreezerState=running\n")
    Req.stubs(:call).returns(
      result: [ { name: "example.com", id: "zone", account: { id: "account" } } ],
      droplets: [ { name: "example.com", id: 1, status: "active", networks: { v4: [ { type: "public", ip_address: "1.2.3.4" } ] } } ],
    )
    Req.stubs(:call).with(has_entry(:content, :text)).returns("nginx")
  end
end
