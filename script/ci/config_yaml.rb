# frozen_string_literal: true

require "psych"
require "yaml"

# Guard configuration files are parsed by the tools that enforce them, so a
# duplicate key must fail loudly: Psych keeps the last value silently, and a
# second budget or a second input list would be invisible in the file.
module ConfigYaml
  class DuplicateKey < StandardError; end

  def self.load(path)
    duplicates = []
    walk(Psych.parse_file(path), duplicates)
    unless duplicates.empty?
      raise DuplicateKey, "duplicate key(s) in #{path}: #{duplicates.uniq.join(', ')}"
    end

    YAML.safe_load_file(path, aliases: false)
  end

  def self.walk(node, duplicates)
    case node
    when Psych::Nodes::Document
      walk(node.root, duplicates)
    when Psych::Nodes::Stream
      node.children.each { |child| walk(child, duplicates) }
    when Psych::Nodes::Mapping
      seen = {}
      node.children.each_slice(2) do |key, value|
        if key.is_a?(Psych::Nodes::Scalar)
          name = key.value
          duplicates << name if seen[name]
          seen[name] = true
        end
        walk(value, duplicates)
      end
    when Psych::Nodes::Sequence
      node.children.each { |child| walk(child, duplicates) }
    end
  end

  private_class_method :walk
end
