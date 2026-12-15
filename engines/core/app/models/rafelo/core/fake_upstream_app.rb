# frozen_string_literal: true

require "json"
require "pathname"

module Rafelo
  module Core
    # The browser smoke's stateless fake upstream (TS-03, rows EU1-EU6). One
    # Rack app serves recorded synthetic fixtures for the configured upstreams
    # at REST paths: GET /<resource> and GET /<resource>/<id> answer that
    # resource's index.json or show.json, from
    # engines/<engine>/spec/fixtures/upstream/<upstream>/ (or the pre-v0.94
    # layout when the app has exactly one upstream). It never serves another
    # upstream's folder or core's own resource fixtures. The separate stateful
    # orders flow lives in script/ci/e2e_upstream.ru (EU6).
    class FakeUpstreamApp
      CORE_ENGINE = "core"
      AUTH_UPSTREAM = "api"
      AUTH_PATH = "/auth/sign_in"
      JSON_HEADERS = { "content-type" => "application/json" }.freeze

      def initialize(root:, upstream: nil, upstreams: nil, all_upstreams: nil, out: $stdout)
        @root = Pathname.new(root.to_s)
        @upstream = upstream&.to_s
        @upstreams = Array(upstreams).map(&:to_s)
        @upstreams = [ @upstream ].compact if @upstreams.empty? && @upstream
        @all_upstreams = Array(all_upstreams).map(&:to_s)
        @all_upstreams = @upstreams if @all_upstreams.empty?
        @out = out
        report_duplicate_fixtures
      end

      def call(env)
        request = Rack::Request.new(env)
        path = request.path_info.to_s
        upstream = @upstream
        if upstream.nil?
          segments = path.split("/").reject(&:empty?)
          upstream = segments.shift
          return not_found if upstream.nil? || !@upstreams.include?(upstream)

          path = "/#{segments.join("/")}"
        end

        return not_found unless upstream_allowed?(upstream)
        return json(200, { status: "ok" }) if request.get? && path == "/__health"
        return handle_auth(upstream) if request.post? && path == AUTH_PATH
        return not_found unless request.get?

        recorded_fixture_response(upstream, path)
      rescue JSON::ParserError
        json(400, { error: { code: "bad_request" } })
      end

      private

      def upstream_allowed?(upstream)
        @upstreams.empty? || @upstreams.include?(upstream)
      end

      def handle_auth(upstream)
        return not_found unless upstream == AUTH_UPSTREAM

        fixture = @root.join("engines", CORE_ENGINE, "spec", "fixtures", "upstream", upstream, "auth", "sign_in.json")
        return not_found unless fixture.file?

        payload = read_json(fixture)
        grants_path = @root.join("config", "grants.json")
        payload = payload.merge("grants" => read_json(grants_path).fetch("grants")) if grants_path.file?
        json(200, payload)
      end

      def recorded_fixture_response(upstream, path)
        segments = path.split("/").reject(&:empty?)
        return not_found unless [ 1, 2 ].include?(segments.length)

        resource = segments.first
        return not_found unless resource.match?(/\A[A-Za-z0-9_-]+\z/)

        file = segments.length == 1 ? "index.json" : "show.json"
        candidates = fixture_candidates(upstream, resource, file)
        return not_found if candidates.empty?

        json(200, read_json(candidates.first))
      end

      def fixture_candidates(upstream, resource, file)
        engine_dirs = Dir.glob(@root.join("engines", "*").to_s).sort
        engine_dirs.filter_map do |engine_dir|
          engine = File.basename(engine_dir)
          next if engine == CORE_ENGINE

          candidates = [
            File.join(engine_dir, "spec", "fixtures", "upstream", upstream, resource, file)
          ]
          if legacy_layout_allowed?(upstream)
            candidates << File.join(engine_dir, "spec", "fixtures", "upstream", resource, file)
          end
          candidates.find { |candidate| File.file?(candidate) }
        end
      end

      def legacy_layout_allowed?(upstream)
        @all_upstreams.length == 1 && @all_upstreams.first == upstream
      end

      def report_duplicate_fixtures
        served = @upstream ? [ @upstream ] : @upstreams
        served.each do |upstream|
          fixtures_for(upstream).group_by { |entry| [ entry[:resource], entry[:file] ] }.each do |(resource, file), entries|
            paths = entries.map { |entry| entry[:path] }.uniq
            next if paths.length < 2

            contents = paths.map { |path| File.read(path) }
            next if contents.uniq.length == 1

            @out.puts(
              "e2e fake upstream #{upstream}: #{resource}/#{file} differs; " \
              "serving the first by engine name: #{paths.map { |path| relative(path) }.join(', ')}"
            )
          end
        end
      end

      def fixtures_for(upstream)
        patterns = [
          @root.join("engines", "*", "spec", "fixtures", "upstream", upstream, "*", "*.json").to_s
        ]
        if legacy_layout_allowed?(upstream)
          patterns << @root.join("engines", "*", "spec", "fixtures", "upstream", "*", "*.json").to_s
        end
        patterns.flat_map { |pattern| Dir.glob(pattern).sort }.uniq.filter_map do |path|
          parts = path.split(File::SEPARATOR)
          engine_dir = parts[parts.index("engines") + 1]
          next if engine_dir == CORE_ENGINE

          file = File.basename(path)
          next unless %w[index.json show.json].include?(file)

          resource = parts[-2]
          next if resource == upstream

          { path: path, resource: resource, file: file }
        end
      end

      def relative(path)
        Pathname.new(path).relative_path_from(@root).to_s
      end

      def read_json(path)
        JSON.parse(File.read(path))
      end

      def json(status, payload)
        body = JSON.generate(payload)
        [ status, JSON_HEADERS.merge("content-length" => body.bytesize.to_s), [ body ] ]
      end

      def not_found
        json(404, { error: { code: "not_found" } })
      end
    end
  end
end
