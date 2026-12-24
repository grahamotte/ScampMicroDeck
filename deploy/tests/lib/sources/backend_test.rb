require_relative "../../test_helper"

class Sources::BackendTest < Minitest::Test
  def test_droplet
    assert Sources::Backend.droplet?
  end

  def test_locations
    locations = Sources::Backend.locations(name: "api")

    assert_includes locations, "location / {"
    assert_includes locations, "proxy_pass http://127.0.0.1:3000;"
    assert_includes locations, "proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;"
    assert_includes locations, "proxy_set_header X-Request-Id $request_id;"
    assert_equal Sources::Backend.proxy_location("/"), locations
    refute_includes locations, "client_max_body_size"
  end

  def test_locations_with_upload_limits
    locations = Sources::Backend.locations(name: "api", uploadLimits: { "/bridge": "100m", "~ ^/files/": "2g" })

    assert_equal 3, locations.scan("location ").size
    assert_match(%r{location /bridge \{\s+client_max_body_size 100m;\s+proxy_pass http://127.0.0.1:3000;}, locations)
    assert_match(%r{location ~ \^/files/ \{\s+client_max_body_size 2g;\s+proxy_pass http://127.0.0.1:3000;}, locations)
    assert_match(%r{location / \{\s+proxy_pass http://127.0.0.1:3000;}, locations)
  end

  def test_locations_with_a_root_upload_limit
    locations = Sources::Backend.locations(name: "api", uploadLimits: { "/": "10m" })

    assert_equal 1, locations.scan("location ").size
    assert_match(%r{location / \{\s+client_max_body_size 10m;}, locations)
  end

  def test_proxy_location
    location = Sources::Backend.proxy_location("/.well-known/")

    assert_includes location, "location /.well-known/ {"
    assert_includes location, "proxy_pass http://127.0.0.1:3000;"
    assert_includes location, "proxy_set_header Host $host;"
  end
end
