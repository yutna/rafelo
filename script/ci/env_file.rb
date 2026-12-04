# frozen_string_literal: true

require "dotenv"

# The `.env.ci.production` file is sourced by the Dockerfile with `set -a`, so
# it follows the shell's dotenv grammar, not a bare `KEY=value` split: an
# indented comment, a blank line, `export KEY=value`, quotes and CRLF are all
# ordinary. `deploy_preflight`, `script/ci/production_routes` and the deployment
# spec read it through this one parser, and the secrets files use the same one,
# so a valid line cannot pass the shell and fail the guard (OPS-06, SEC-07).
#
# Substitutions are disabled: no `$VAR` or `$(...)` is evaluated while a guard
# reads key names, and a command substitution never runs in CI.
module EnvFile
  class Parser < Dotenv::Parser
    def self.substitutions
      []
    end
  end

  def self.parse(content)
    Parser.new(content, overwrite: true).call
  end

  def self.to_h(path)
    parse(File.read(path))
  end

  def self.keys(path)
    to_h(path).keys
  end
end
