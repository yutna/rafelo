# frozen_string_literal: true

require "pathname"

# The browser smoke's configuration helpers (TS-03, rows EU1 and EU5): the
# base-URL map for every configured upstream and the pre-v0.94 fixture-layout
# preflight. Both are plain functions so the case table has unit canaries.
module E2eConfig
  module_function

  def base_urls(upstreams:, port:, upstream_port:, stateful:)
    Array(upstreams).to_h do |name|
      name = name.to_s
      base = if name == stateful.to_s
        "http://127.0.0.1:#{upstream_port}/"
      else
        "http://localhost:#{port}/core/e2e_upstreams/#{name}/"
      end
      [ name, base ]
    end
  end

  def legacy_dirs(root = ".")
    base = File.expand_path(root)
    Dir.glob(File.join(base, "engines", "*", "spec", "fixtures", "upstream", "*", "{index,show}.json"))
      .sort
      .map { |path| File.dirname(path.delete_prefix("#{base}/")) }
      .uniq
  end

  def legacy_errors(root, upstream_count)
    return [] if upstream_count.to_i <= 1

    legacy_dirs(root).map do |dir|
      "e2e: legacy fixture folder #{dir} cannot be served with more than one upstream; " \
        "move it to engines/<engine>/spec/fixtures/upstream/<upstream>/<resource>/ under the upstream its gateway calls, " \
        "and update the request spec paths that read it"
    end
  end
end
