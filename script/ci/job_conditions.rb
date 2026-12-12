# frozen_string_literal: true

# WF-03: the declared condition of every job in .github/workflows/ci.yml and
# the payload workflow. A nil entry means the job must run on every event; any
# other entry is the exact `if:` text the workflow must carry. `ci_ok` accepts
# a skipped result only for a job whose own `if:` is the declared one, and
# `workflow_policy` fails when the workflow drifts from this table.
module JobConditions
  READY = "(github.event_name != 'pull_request' || github.event.pull_request.draft == false)"

  CONDITIONS = {
    "image" => nil,
    "affected" => nil,
    "lockfile" => "needs.affected.outputs.mode == 'lockfile'",
    "actionlint" => nil,
    "scan_ruby" => nil,
    "scan_js" => nil,
    "lint" => nil,
    "test" => "needs.affected.outputs.mode != 'lockfile'",
    "guards" => nil,
    "canaries" => nil,
    "deploy-preflight" => nil,
    "concurrency" => "needs.affected.outputs.mode != 'lockfile'",
    "e2e" => "needs.affected.outputs.mode != 'lockfile'",
    "examples-removable" => "needs.affected.outputs.mode != 'lockfile' && #{READY}",
    "adoption-needed" => nil,
    "adoption" => "needs.adoption-needed.outputs.current == 'true' && #{READY}",
    "adoption-update" => "needs.adoption-needed.outputs.update == 'true' && #{READY}",
    "production-image-needed" => nil,
    "production-image" => "needs.production-image-needed.outputs.run == 'true'",
    "smoke-needed" => "needs.affected.outputs.mode != 'lockfile'",
    "generator-smoke" => "needs.affected.outputs.mode != 'lockfile' && needs.smoke-needed.outputs.run == 'true'",
    "gate" => "needs.affected.outputs.mode != 'lockfile' && #{READY}",
    "touch-rate" => "github.event_name == 'schedule' || github.event_name == 'workflow_dispatch'",
    "ci-ok" => "always()"
  }.freeze

  # WF-03: a skipped job is acceptable only when its own `if:` declares the
  # skip reason. The comparison ignores spacing, as the workflow may wrap it.
  def self.declares?(name, statement)
    declared = CONDITIONS[name.to_s]
    return false if declared.nil?

    normalize(declared) == normalize(statement)
  end

  def self.declared?(name)
    CONDITIONS.key?(name.to_s)
  end

  def self.normalize(statement)
    statement.to_s.gsub(/\s+/, "")
  end
end
