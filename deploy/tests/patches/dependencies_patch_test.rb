require_relative "../test_helper"

class DependenciesPatchTest < Minitest::Test
  def test_always_with_installed_dependencies
    commands = []
    Cmd.stubs(:ssh).with { |command, *| commands << command; true }.returns("/usr/bin/tool")

    DependenciesPatch.always

    assert_includes commands, "which ffmpeg"
    assert_includes commands, "which convert"
    assert_includes commands, "which mise"
    assert_includes commands, 'mise settings add idiomatic_version_file_enable_tools "[]"'
    assert_includes commands, "mise settings set ruby.compile=false"
    assert_includes commands, "sudo rm -f /usr/local/bin/opencode && rm -rf ~/.opencode"
    assert_includes commands, "cd /var/www/example.com && mise prune --yes && mise cache clear"
    refute commands.any? { |command| command.include?("https://opencode.ai/install") }
    refute commands.any? { |command| command.include?("apt install -y mise") }
  end

  def test_always_installs_missing_dependencies
    commands = []
    Cmd.stubs(:ssh).with { |command, *| commands << command; true }.returns("")

    DependenciesPatch.always

    assert_includes commands, "sudo apt-get install -y ffmpeg"
    assert_includes commands, "sudo apt-get install -y imagemagick"
    assert_includes commands, "sudo apt-get install -y unzip"
    assert commands.any? { |command| command.include?("awscli-exe-linux-$(uname -m).zip") && command.include?("sudo ./aws/install --update") }
    assert commands.any? { |command| command.include?("d=$(mktemp -d) && trap 'rm -rf \"$d\"' EXIT && cd \"$d\"") && command.include?("awscliv2.zip") }
    assert_includes commands, 'c=$(readlink -e /usr/local/aws-cli/v2/current) && sudo find /usr/local/aws-cli/v2 -mindepth 1 -maxdepth 1 -type d ! -path "$c" -exec rm -rf {} +'
    assert_includes commands, "sudo apt install -y mise"
  end

  def test_needed
    versions = DependenciesPatch.send(:tool_versions).transform_values { |version| [ { version:, installed: true } ] }
    Cmd.expects(:ssh).with("mise list --json").returns(JSON.generate(versions))
    refute DependenciesPatch.needed?

    DependenciesPatch.instance_variable_set(:@current_versions, nil)
    Cmd.expects(:ssh).with("mise list --json").returns("{}")
    assert DependenciesPatch.needed?
  end

  def test_tool_versions
    versions = DependenciesPatch.send(:tool_versions)

    assert_equal "4.0.10", versions.fetch("ruby")
    assert_equal "26.15.1", versions.fetch("node")
    assert_equal "2.6.7", versions.fetch("opencode")
  end

  def test_tool_versions_include_project_tools
    write_mise_configs(
      project: "[tools]\nnode = \"20.0.0\"\nuv = \"0.14.0\"\n\n[tasks.\"test:project\"]\nrun = \"true\"\n",
      root: "[settings]\nruby.compile = false\n\n[tools]\nnode = \"26.15.1\"\nruby = \"4.0.10\"\n\n[env]\nLANG = \"en_US.UTF-8\"\n",
    )

    assert_equal(
      { "node" => "26.15.1", "uv" => "0.14.0", "ruby" => "4.0.10" },
      DependenciesPatch.send(:tool_versions),
    )
  end

  def test_tool_versions_with_empty_project_config
    write_mise_configs(project: "", root: "[tools]\nruby = \"4.0.10\"\n")

    assert_equal({ "ruby" => "4.0.10" }, DependenciesPatch.send(:tool_versions))
  end

  def test_needed_when_project_tool_is_missing
    write_mise_configs(project: "[tools]\nuv = \"0.14.0\"\n", root: "[tools]\nruby = \"4.0.10\"\n")
    ruby = { ruby: [ { version: "4.0.10", installed: true } ] }
    Cmd.expects(:ssh).with("mise list --json").returns(JSON.generate(ruby))
    assert DependenciesPatch.needed?

    DependenciesPatch.instance_variable_set(:@current_versions, nil)
    Cmd.expects(:ssh).with("mise list --json").returns(JSON.generate(ruby.merge(uv: [ { version: "0.14.0", installed: true } ])))
    refute DependenciesPatch.needed?
  end

  def test_apply
    commands = []
    Cmd.stubs(:ssh).with { |command, *| commands << command; true }

    DependenciesPatch.apply

    assert_includes commands, "cd /var/www/example.com && mise -y trust -a"
    assert commands.any? { |command| command.include?("build-essential") }
    assert_includes commands, "mkdir -p ~/tmp"
    assert commands.any? { |command| command.include?("mise install --yes") }
    assert_equal "cd /var/www/example.com && mise cache clear", commands.last
  end

  def test_current_versions_handles_failure
    Cmd.expects(:ssh).with("mise list --json").raises("failure")

    assert_equal({}, DependenciesPatch.send(:current_versions))
  end

  private

  def write_mise_configs(project:, root:)
    project_path = File.join(@deploy_test_dir, "project.toml")
    root_path = File.join(@deploy_test_dir, "mise.toml")
    File.write(project_path, project)
    File.write(root_path, root)
    Constants.mise_config_paths = [ project_path, root_path ]
  end
end
