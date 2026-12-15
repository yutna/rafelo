# frozen_string_literal: true

require "erb"
require "json"

# TS-03, rows EP1-EP6: the browser smoke's path list. Every module's GET
# index/show/new/edit page route, plus the app's home page and component
# catalog, under the default locale from config/locales.yml. The runner skips
# a BE-18 download controller by its class, never by its name, and prints each
# dynamic route it cannot visit.
module E2ePaths
  module_function

  def paths(modules: Rafelo::Core::Modules, root: Rails.root, out: $stderr)
    locale = Rafelo::Core::Locales.default.to_s
    paths = [ "/#{locale}", "/#{locale}/component_catalog" ]

    modules.each do |mod|
      prefix = mod.path.to_s.sub(%r{/\z}, "")
      mod.engine.routes.routes.each do |route|
        next unless route.verb == "GET"

        action = route.defaults[:action].to_s
        next unless %w[index show new edit].include?(action)
        next if download_controller?(route.defaults[:controller].to_s)

        spec = route.path.spec.to_s.sub("(.:format)", "")
        tokens = spec.scan(/(?:\*|:)([A-Za-z_][A-Za-z0-9_]*)/).flatten
        if tokens.any? { |token| token != "id" }
          out.puts "e2e: not visited: /#{locale}#{prefix}#{spec} (dynamic segment)"
          next
        end

        rendered = spec.gsub(":id", ERB::Util.url_encode(record_id(root, mod.key.to_s, spec)))
        path = if spec == "/"
          "/#{locale}#{prefix}"
        else
          "/#{locale}#{prefix}#{rendered}"
        end
        paths << path
      end
    end

    paths.uniq
  end

  def download_controller?(controller_path)
    return false if controller_path.empty?

    klass = Object.const_get("#{controller_path.camelize}Controller")
    klass.is_a?(Class) && klass <= Rafelo::Core::DownloadController
  rescue NameError
    false
  end

  def record_id(root, module_key, spec)
    resource = spec.split("/").reject(&:empty?).first
    return "1" if resource.nil?

    fixture = Dir[root.join("engines", module_key, "spec", "fixtures", "upstream", "*", resource, "show.json").to_s].sort.first
    return "1" unless fixture

    id = JSON.parse(File.read(fixture)).dig("data", "id")
    id.nil? || id.to_s.empty? ? "1" : id.to_s
  rescue JSON::ParserError
    "1"
  end
end
