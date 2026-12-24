require_relative "../test_helper"

class DnsPatchTest < Minitest::Test
  def test_needed_without_zone
    Req.expects(:call).returns(result: [])

    assert DnsPatch.needed?
  end

  def test_needed_with_different_records
    Req.expects(:call).with(has_entry(:url, "https://api.cloudflare.com/client/v4/zones"))
      .returns(result: [ { name: "example.com", id: "zone" } ])
    Req.expects(:call).with(has_entry(:url, "https://api.cloudflare.com/client/v4/zones/zone/dns_records"))
      .returns(result: [])
    Req.expects(:call).with(has_entry(:url, "https://api.digitalocean.com/v2/droplets"))
      .returns(droplets: [ active_instance ])

    assert DnsPatch.needed?
  end

  def test_apply_creates_zone_and_records
    Req.expects(:call).with do |options|
      options[:url] == "https://api.cloudflare.com/client/v4/zones" && options[:method].blank?
    end.twice.returns(
      { result: [] },
      { result: [ { name: "example.com", id: "zone" } ] },
    )
    Req.expects(:call).with(has_entries(method: :post, url: "https://api.cloudflare.com/client/v4/zones"))
    Req.expects(:call).with(has_entry(:url, "https://api.cloudflare.com/client/v4/zones/zone/dns_records"))
      .returns(result: [])
    Req.expects(:call).with(has_entry(:url, "https://api.digitalocean.com/v2/droplets"))
      .returns(droplets: [ active_instance ])
    Req.expects(:call).with(has_entries(method: :post, url: "https://api.cloudflare.com/client/v4/zones/zone/dns_records"))
      .times(4)

    DnsPatch.apply
  end

  def test_apply_leaves_unmanaged_records_alone
    config = JSON.parse(File.read(Constants.config_path)).merge("unmanagedDnsComments" => [ "Managed elsewhere" ])
    File.write(Constants.config_path, JSON.generate(config))
    Constants.instance_variable_set(:@config, nil)
    Req.expects(:call).with(has_entry(:url, "https://api.cloudflare.com/client/v4/zones"))
      .returns(result: [ { name: "example.com", id: "zone" } ])
    Req.expects(:call).with(has_entry(:url, "https://api.cloudflare.com/client/v4/zones/zone/dns_records"))
      .returns(result: [
        { id: "old", name: "app.example.com", type: "A", content: "9.9.9.9", comment: nil },
        { id: "home", name: "home.example.com", type: "A", content: "5.6.7.8", comment: "Managed elsewhere" },
      ])
    Req.expects(:call).with(has_entry(:url, "https://api.digitalocean.com/v2/droplets"))
      .returns(droplets: [ active_instance ])
    Req.expects(:call).with(has_entries(method: :delete, url: "https://api.cloudflare.com/client/v4/zones/zone/dns_records/old"))
    Req.expects(:call).with(has_entries(method: :delete, url: "https://api.cloudflare.com/client/v4/zones/zone/dns_records/home")).never
    Req.expects(:call).with(has_entries(method: :post, url: "https://api.cloudflare.com/client/v4/zones/zone/dns_records"))
      .times(4)

    DnsPatch.apply
  end

  private

  def active_instance
    {
      name: "example.com",
      status: "active",
      networks: { v4: [ { type: "public", ip_address: "1.2.3.4" } ] },
    }
  end
end
