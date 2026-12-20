# expected offenses: 5
class EscapedUpstreamCanary < Rafelo::Core::Gateway
  def find(id)
    client.get("invoices/#{id}")
    client.stream(:get, "reports/#{id}") { |chunk| chunk }
    client.get("x/#{id}/y")
    client.send(:get, "other/#{id}")
    client.get("invoices/#{ERB::Util.url_encode(id)}")
    client.get("invoices/#{Rafelo::Core::UpstreamPath.segment(id)}")
    client.get("invoices")
    client.get(path)
  end
end
note = "class X < Rafelo::Core::Gateway; client.get(\"x/#{id}\"); end" # client.get("x/#{id}") in a comment
