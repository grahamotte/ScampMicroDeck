require_relative "../../test_helper"

class Sources::PortTest < Minitest::Test
  def test_droplet
    assert Sources::Port.droplet?
  end

  def test_locations
    locations = Sources::Port.locations(name: "media", port: 8096)

    assert_includes locations, "location / {"
    assert_includes locations, "proxy_pass http://127.0.0.1:8096;"
    assert_includes locations, "proxy_set_header X-Forwarded-Proto $scheme;"
    assert_includes locations, "proxy_set_header Upgrade $http_upgrade;"
    assert_includes locations, 'proxy_set_header Connection "upgrade";'
    assert_includes locations, "proxy_buffering off;"
    assert_includes locations, "client_max_body_size 0;"
    assert_equal 1, locations.scan("location ").size
  end

  def test_proxy_location_with_directives
    location = Sources::Port.proxy_location("/private/", { name: "media", port: 8096 }, "deny all;")

    assert_match(%r{location /private/ \{\s+deny all;\s+proxy_pass http://127.0.0.1:8096;}, location)
  end
end
