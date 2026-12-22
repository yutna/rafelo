# frozen_string_literal: true

require "rails_helper"
require "fileutils"
require "open3"
require "tmpdir"
require "yaml"

# The production-image job boots the final image with throwaway credentials.
# They must never touch the tracked config/credentials/production.yml.enc
# (BE-08, SEC-07). The repository and the payload run the same proof.
RSpec.describe "Production image workflow" do
  %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].each do |path|
    describe path do
      let(:jobs) { YAML.safe_load_file(Rails.root.join(path), aliases: true).fetch("jobs") }
      let(:job) { jobs.fetch("production-image") }
      let(:steps) { job.fetch("steps") }

      def step(name)
        steps.find { |candidate| candidate["name"] == name }
      end

      def step_names
        steps.map { |candidate| candidate["name"] }
      end

      def runs?(path)
        _out, _err, status = Open3.capture3(
          Rails.root.join("script/ci/path_match").to_s,
          "--list", "production_image_skip", "--all", "--null",
          stdin_data: "#{path}\0"
        )
        !status.success?
      end

      # Execute the boot step with fake docker/curl commands that record every
      # call and return the marker and health responses, so a probe moved out
      # of the executed path cannot stay green on matching text alone (TS-07).
      def execute_boot_step(curl_healthy: true, container_running: true, ready_healthy: true)
        script = step("Boot the production image and check /up").fetch("run")

        Dir.mktmpdir("rafelo-boot-") do |root|
          bin = File.join(root, "bin")
          FileUtils.mkdir_p(bin)
          calls_path = File.join(root, "calls")
          psql_path = File.join(root, "psql.sql")
          File.write(calls_path, "")
          File.write(psql_path, "")

          {
            "docker" => <<~SH,
              #!/usr/bin/env bash
              set -euo pipefail
              printf 'docker\\037%s\\036' "$*" >> "$FAKE_BOOT_CALLS"
              case "${1:-}" in
                logs)
                  printf '%s\\n' "rafelo:audit:partitions: ready" "SolidQueue-1 started"
                  ;;
                inspect)
                  printf '%s\\n' "${FAKE_CONTAINER_RUNNING:-true}"
                  ;;
                exec)
                  if [[ "$*" == *" psql "* ]]; then
                    /bin/cat > "$FAKE_BOOT_PSQL"
                  fi
                  ;;
              esac
            SH
            "curl" => <<~SH,
              #!/usr/bin/env bash
              set -euo pipefail
              printf 'curl\\037%s\\036' "$*" >> "$FAKE_BOOT_CALLS"
              if [[ "$*" == *"/core/ready"* ]]; then
                exit "${FAKE_READY_EXIT:-0}"
              fi
              exit "${FAKE_CURL_EXIT:-0}"
            SH
            "sleep" => "#!/usr/bin/env bash\nexit 0\n",
            "cat" => "#!/usr/bin/env bash\nprintf '%s\\n' 0123456789abcdef0123456789abcdef\n"
          }.each do |name, body|
            path = File.join(bin, name)
            File.write(path, body)
            File.chmod(0o755, path)
          end

          env = {
            "PATH" => "#{bin}:#{ENV.fetch('PATH')}",
            "FAKE_BOOT_CALLS" => calls_path,
            "FAKE_BOOT_PSQL" => psql_path,
            "FAKE_CONTAINER_RUNNING" => container_running ? "true" : "false",
            "FAKE_CURL_EXIT" => curl_healthy ? "0" : "22",
            "FAKE_READY_EXIT" => ready_healthy ? "0" : "22",
            "POSTGRES_PASSWORD" => "postgres"
          }
          stdout, stderr, status = Open3.capture3(env, "bash", "-c", script)
          calls = File.read(calls_path).split("\x1e").map { |entry| entry.split("\x1f", 2) }
          { stdout: stdout, stderr: stderr, status: status, calls: calls, psql: File.read(psql_path) }
        end
      end

      it "runs for every production input and skips only the non-image allowlist" do
        %w[
          Dockerfile
          .dockerignore
          .ruby-version
          Gemfile
          Gemfile.lock
          package.json
          package-lock.json
          vendor/thing.gemspec
          .env.ci.production
          config/credentials/dummy.key
          config/credentials/dummy.yml.enc
          config/application.rb
          config/boot.rb
          config/environment.rb
          config/environments/production.rb
          config/database.yml
          config/storage.yml
          config/initializers/any_initializer.rb
          config/puma.rb
          config/routes.rb
          config.ru
          config/core.yml
          config/upstreams.yml
          config/budgets.yml
          config/flags.yml
          config/cache.yml
          config/cable.yml
          config/queue.yml
          config/recurring.yml
          config/locales.yml
          config/locales/th.yml
          config/vite.json
          db/structure.sql
          Rakefile
          app/models/user.rb
          app/frontend/pages/home.tsx
          engines/core/app/models/rafelo/core/gateway.rb
          engines/core/lib/rafelo/core/engine.rb
          engines/core/config/locales/en.yml
          engines/core/db/migrate/20260101000000_create_widgets.rb
          lib/tasks/ci.rake
          script/ops/database_roles.sql
          bin/docker-entrypoint
          bin/rails
          bin/thrust
          .github/workflows/ci.yml
          config/frontend_aliases.mts
          vite.config.mts
          tsconfig.base.json
          app/frontend/pages/สวัสดี.tsx
          engines/core/lib/generators/foo.rb
        ].each do |input|
          expect(runs?(input)).to be(true)
        end

        # A path the old positive list did not name now runs by default; the
        # skip list is the only skip, so over-selection is the safe outcome.
        %w[
          bin/check
          config/initializers.rb
          config/routes.rb.bak
          config/deploy.yml
          config/production_routes.yml
          engines/core/spec/requests/gateway_spec.rb
          prefix/Dockerfile
        ].each do |input|
          expect(runs?(input)).to be(true)
        end

        %w[
          docs/readme.md
          docs/architecture/09_enforcement.md
          spec/template/production_image_workflow_spec.rb
          e2e/app.spec.ts
          AGENTS.md
          CLAUDE.md
          README.md
          LICENSE
          THIRD_PARTY_NOTICES.md
          .opencode/skills/x/SKILL.md
          .claude/settings.json
        ].each do |input|
          expect(runs?(input)).to be(false)
        end
      end

      it "drains a change set larger than the pipe buffer before matching" do
        paths = [ "Dockerfile" ] + 5_000.times.map { |index| "docs/generated/#{index}.md" }
        input = paths.join("\0")

        _out, _err, status = Open3.capture3(
          Rails.root.join("script/ci/path_match").to_s,
          "--list", "production_image_skip", "--all", "--null",
          stdin_data: input
        )

        expect(input.bytesize).to be > 64 * 1024
        expect(status).not_to be_success
      end

      it "matches every repository file the boot steps mount" do
        mounts = steps.filter_map { |candidate| candidate["run"] }
          .flat_map { |run| run.scan(/-v "\$PWD\/([^:"]+):/).flatten }
          .uniq

        expect(mounts).to include("script/ops/database_roles.sql")
        mounts.each { |mount| expect(runs?(mount)).to be(true) }
      end

      it "wires the decision output to the production image job" do
        needed = jobs.fetch("production-image-needed")
        decide = needed.fetch("steps").find { |candidate| candidate["id"] == "decide" }

        expect(needed.dig("outputs", "run")).to eq("${{ steps.decide.outputs.run }}")
        expect(decide.dig("env", "EVENT_NAME")).to eq("${{ github.event_name }}")
        expect(decide.dig("env", "BASE_SHA"))
          .to eq("${{ github.event_name == 'push' && github.event.before || 'HEAD^1' }}")
        expect(decide.fetch("run")).to include(
          '[ "$EVENT_NAME" = "schedule" ] || [ "$EVENT_NAME" = "workflow_dispatch" ]'
        )
        expect(decide.fetch("run")).to include(
          "script/ci/path_match --list production_image_skip --all --null --paths"
        )
        expect(decide.fetch("run")).to include("git diff --name-only -z")
        expect(decide.fetch("run")).not_to include("grep -Eq")
        expect(job.fetch("needs")).to include("production-image-needed")
        expect(job.fetch("if")).to eq("needs.production-image-needed.outputs.run == 'true'")
      end

      it "runs against a real Postgres for the boot" do
        expect(job.dig("services", "postgres", "image")).to include("postgres")
        expect(job.dig("services", "postgres", "ports")).to include("5432:5432")
      end

      it "encrypts the throwaway credentials outside the workspace" do
        writer = step("Write throwaway production credentials")

        expect(writer).not_to be_nil
        expect(writer.fetch("run")).to match(%r{config_path: "/tmp/[a-z_]+-production\.yml\.enc"})
        expect(writer.fetch("run")).not_to include('config_path: "config/credentials/')
      end

      it "mounts the temporary credentials into both database and boot containers" do
        writer = step("Write throwaway production credentials").fetch("run")
        encrypted = writer[/config_path: "([^"]+)"/, 1]
        mount = "-v #{encrypted}:/rails/config/credentials/production.yml.enc:ro"

        [ "Prepare the image database", "Boot the production image and check /up" ].each do |name|
          expect(step(name).fetch("run")).to include(mount)
        end
      end

      it "prepares the image database and boots the server to answer /up" do
        image = step("Build the production image").fetch("run")[/docker build -t (\S+) \./, 1]
        prepare = step("Prepare the image database").fetch("run")
        boot = step("Boot the production image and check /up").fetch("run")

        roles = step("Create the runtime and migration roles").fetch("run")
        expect(image).to be_a(String).and be_present
        expect(prepare).to include("./bin/rails db:prepare")
        expect(prepare).to include(" #{image} ./bin/rails db:prepare")
        expect(prepare).to include("ACME_DATABASE_ROLE=migration")
        expect(step("Check psql in the image").fetch("run")).to include("psql --version")
        expect(roles).to include("script/ops/database_roles.sql")
        expect(roles).to include("-v runtime_password=postgres -v migration_password=postgres")
        expect(roles).to include("#{image} psql")
        expect(step_names.index("Prepare the image database"))
          .to be < step_names.index("Create the runtime and migration roles")
        expect(step_names.index("Create the runtime and migration roles"))
          .to be < step_names.index("Boot the production image and check /up")
        expect(boot).to include("-e DB_USER=acme_runtime -e DB_PASSWORD=postgres")
        expect(boot).to include("-e DB_MIGRATION_USER=acme_migrator -e DB_MIGRATION_PASSWORD=postgres")
        expect(boot).to include("-e SOLID_QUEUE_IN_PUMA=true")
        expect(boot).not_to include("./bin/rails server -b")
        expect(boot).to match(/^\s+#{Regexp.escape(image)}\s*$/)
        expect(boot).to include("-e HTTP_PORT=8080")
        expect(boot).to include('grep -F "rafelo:audit:partitions:" >/dev/null')
        expect(boot).to include('grep -F "SolidQueue-" >/dev/null')
        expect(boot).not_to include("grep -Fq")
        expect(boot).to include(
          "curl -fsS --connect-timeout 2 --max-time 5 http://127.0.0.1:8080/up"
        )
        expect(step("Remove the boot container").fetch("if")).to eq("always()")
      end

      it "threads one Postgres password through the service and every superuser check" do
        password = job.dig("env", "POSTGRES_PASSWORD")
        expect(password).to be_a(String).and be_present
        expect(job.dig("services", "postgres", "env", "POSTGRES_PASSWORD"))
          .to eq("${{ env.POSTGRES_PASSWORD }}")

        prepare = step("Prepare the image database").fetch("run")
        roles = step("Create the runtime and migration roles").fetch("run")
        boot = step("Boot the production image and check /up").fetch("run")

        expect(prepare).to include('-e DB_USER=postgres -e DB_PASSWORD="$POSTGRES_PASSWORD"')
        expect(prepare).to include(
          '-e DB_MIGRATION_USER=postgres -e DB_MIGRATION_PASSWORD="$POSTGRES_PASSWORD"'
        )
        expect(roles).to include('-e PGPASSWORD="$POSTGRES_PASSWORD"')
        expect(boot).to include('-e PGPASSWORD="$POSTGRES_PASSWORD"')
        steps.each do |candidate|
          expect(candidate["run"].to_s).not_to include("PGPASSWORD=postgres")
        end
      end

      it "uses one database name in the prepare, role, and boot steps" do
        prepare = step("Prepare the image database").fetch("run")
        roles = step("Create the runtime and migration roles").fetch("run")
        boot = step("Boot the production image and check /up").fetch("run")

        database = prepare[/-e DB_NAME=(\S+)/, 1]

        expect(database).to be_a(String).and be_present
        expect(roles).to include("-d #{database}")
        expect(boot).to include("-e DB_NAME=#{database}")
      end

      it "executes the runner and privilege probes on the /up success path" do
        outcome = execute_boot_step

        expect(outcome[:status]).to be_success
        expect(outcome[:stderr]).to eq("")
        expect(outcome[:stdout]).to include(
          "production image booted and answered /up (Thruster + Puma)",
          "Solid Queue supervisor started",
          "Solid Queue ran the probe job",
          "the server and queue worker each connect as acme_runtime"
        )

        calls = outcome[:calls]
        run_index = calls.index { |command, args| command == "docker" && args.start_with?("run -d") }
        curl_index = calls.index { |command, args| command == "curl" && args.include?("/up") }
        logs = calls.each_index.select do |index|
          calls[index][0] == "docker" && calls[index][1].start_with?("logs ")
        end
        inspect_index = calls.index { |command, args| command == "docker" && args.start_with?("inspect ") }
        runner_index = calls.index do |command, args|
          command == "docker" && args.include?("./bin/rails runner")
        end
        ready_index = calls.index { |command, args| command == "curl" && args.include?("/core/ready") }
        psql_index = calls.index { |command, args| command == "docker" && args.include?(" psql ") }

        expect([ run_index, curl_index, inspect_index, runner_index, ready_index, psql_index ])
          .to all(be_a(Integer))
        expect(curl_index).to be > run_index
        expect(logs.length).to be >= 2
        expect(logs.min).to be > curl_index
        expect(inspect_index).to be > logs.max
        expect(runner_index).to be > inspect_index
        expect(ready_index).to be > runner_index
        expect(psql_index).to be > ready_index
        expect(calls[ready_index].last).to include("Host: localhost", "http://127.0.0.1:8080/core/ready")

        runner = calls[runner_index].last
        expect(runner).to include(
          "SELECT current_user",
          "the app connected as",
          'ENV.fetch("DB_USER")',
          "Rafelo::Core::IdempotencySweepJob.perform_later",
          "SolidQueue::Job.uncached",
          "the Solid Queue probe job did not finish"
        )
        expect(runner.index("SELECT current_user"))
          .to be < runner.index("Rafelo::Core::IdempotencySweepJob.perform_later")

        psql = calls[psql_index].last
        expect(psql).to include("-U postgres", "-v ON_ERROR_STOP=1", "-tA")
        expect(outcome[:psql]).to include(
          "pg_stat_activity",
          "pid <> pg_backend_pid()",
          "usename <> 'acme_runtime'",
          "usename = 'acme_runtime'",
          "runtime_count < 2",
          "the server and queue worker did not both connect as acme_runtime",
          "pg_roles",
          "rolsuper",
          "a database role has elevated privileges",
          "pg_auth_members",
          "a database role holds a role membership",
          "pg_get_userbyid(datdba)",
          "the runtime role owns the database"
        )
        expect(outcome[:psql]).not_to include("application_name")
      end

      it "does not sample the backends when the database readiness probe fails" do
        outcome = execute_boot_step(ready_healthy: false)

        expect(outcome[:status]).not_to be_success
        expect(outcome[:stderr]).to include("the server did not answer the database readiness probe")
        expect(outcome[:stdout]).not_to include("the server and queue worker each connect as acme_runtime")
        expect(outcome[:calls].any? do |command, args|
          command == "docker" && args.include?(" psql ")
        end).to be(false)
        expect(outcome[:psql]).to be_empty
      end

      it "does not run the probes when /up never becomes healthy" do
        outcome = execute_boot_step(curl_healthy: false, container_running: false)

        expect(outcome[:status]).not_to be_success
        expect(outcome[:stderr]).to include("production image failed to boot")
        expect(outcome[:stdout]).not_to include(
          "Solid Queue ran the probe job",
          "the server and queue worker each connect as acme_runtime"
        )
        expect(outcome[:calls].any? do |command, args|
          command == "docker" && args.include?("./bin/rails runner")
        end).to be(false)
        expect(outcome[:calls].any? do |command, args|
          command == "docker" && args.include?(" psql ")
        end).to be(false)
        expect(outcome[:psql]).to be_empty
      end

      it "stops before the probes when the container dies after the queue marker" do
        outcome = execute_boot_step(container_running: false)

        expect(outcome[:status]).not_to be_success
        expect(outcome[:stderr]).to include("the container stopped after the Solid Queue marker")
        expect(outcome[:stdout]).not_to include("Solid Queue ran the probe job")
        expect(outcome[:calls].any? do |command, args|
          command == "docker" && args.include?("./bin/rails runner")
        end).to be(false)
        expect(outcome[:calls].any? do |command, args|
          command == "docker" && args.include?(" psql ")
        end).to be(false)
      end

      it "proves the tracked credentials file is unchanged after the build" do
        expect(step("Verify the tracked production credentials are untouched").fetch("run"))
          .to include("git diff --exit-code -- config/credentials/production.yml.enc")
        expect(step_names.index("Write throwaway production credentials"))
          .to be < step_names.index("Build the production image")
        expect(step_names.index("Verify the tracked production credentials are untouched"))
          .to be > step_names.index("Build the production image")
      end
    end
  end
end
