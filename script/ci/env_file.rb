# frozen_string_literal: true

require "dotenv"

# The `.env.ci.production` file is sourced by the Dockerfile with `set -a`, so
# it must use the forms Dotenv and the shell read the same way: an indented
# comment, a blank line, `export KEY=value`, quotes and CRLF are ordinary. The
# deploy preflight refuses the forms where the two differ (spaces around `=`,
# a bare key, a space after `=`, a BOM); this parser reads the file with the
# Dotenv grammar, so it would otherwise pass a line the shell does not assign.
# `deploy_preflight`, `script/ci/production_routes` and the deployment spec
# read it through this one parser, and the secrets files use the same one.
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
