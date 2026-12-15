# frozen_string_literal: true

require "json"

config_path = ARGV.fetch(0)
base_urls = JSON.parse(ARGV.fetch(1))

base_urls.each do |name, base_url|
  block = File.read(config_path)[/^  #{Regexp.escape(name)}:\s*$(.*?)(?=^  [A-Za-z0-9_-]+:\s*$|^\S|\z)/m, 1].to_s
  variables = block.scan(/ENV(?:\.fetch\s*\(\s*|\[\s*)["']([A-Za-z0-9_]+)["']/).flatten.uniq
  variables.each { |variable| puts "#{variable}\t#{base_url}" }
end
