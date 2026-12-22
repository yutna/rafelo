# frozen_string_literal: true

require "rails_helper"
require "open3"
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

      it "proves the Solid Queue supervisor keeps running after the marker" do
        boot = step("Boot the production image and check /up").fetch("run")

        expect(boot).to include("supervisor=false")
        expect(boot).to include('if [ "$supervisor" != true ]')
        expect(boot).to match(/Solid Queue supervisor started"\n\s+sleep 5\n/)
        expect(boot).to include("the container stopped after the Solid Queue marker")
        expect(boot).to include("Rafelo::Core::IdempotencySweepJob.perform_later")
        expect(boot).to include("SolidQueue::Job.uncached")
        expect(boot).to include("the Solid Queue probe job did not finish")
        expect(boot).to include("Solid Queue ran the probe job")
        expect(boot.index("Solid Queue supervisor started"))
          .to be < boot.index("Rafelo::Core::IdempotencySweepJob.perform_later")
        expect(boot.index("Rafelo::Core::IdempotencySweepJob.perform_later"))
          .to be < boot.index("Solid Queue ran the probe job")
      end

      it "proves a runner process connects as the runtime role" do
        boot = step("Boot the production image and check /up").fetch("run")

        expect(boot).to include("SELECT current_user")
        expect(boot).to include("the app connected as")
        expect(boot).to include('ENV.fetch("DB_USER")')
        expect(boot.index("SELECT current_user"))
          .to be < boot.index("Rafelo::Core::IdempotencySweepJob.perform_later")
      end

      it "proves the server's backends use the runtime role" do
        boot = step("Boot the production image and check /up").fetch("run")

        expect(boot).to include("-U postgres")
        expect(boot).to include("pg_stat_activity")
        expect(boot).to include("pid <> pg_backend_pid()")
        expect(boot).to include("usename <> 'acme_runtime'")
        expect(boot).to include("the server and queue worker did not connect as acme_runtime")
        expect(boot).to include("at least one app backend connects as the runtime role")
        expect(boot.index("Solid Queue ran the probe job"))
          .to be < boot.index("pg_stat_activity")
        expect(boot.index("pg_stat_activity"))
          .to be < boot.index("at least one app backend connects as the runtime role")
      end

      it "proves the database roles have no elevated privileges or memberships" do
        boot = step("Boot the production image and check /up").fetch("run")

        expect(boot).to include("pg_roles")
        expect(boot).to include("rolsuper")
        expect(boot).to include("a database role has elevated privileges")
        expect(boot).to include("pg_auth_members")
        expect(boot).to include("a database role holds a role membership")
        expect(boot).to include("pg_get_userbyid(datdba)")
        expect(boot).to include("the runtime role owns the database")
        expect(boot.index("a database role has elevated privileges"))
          .to be < boot.index("at least one app backend connects as the runtime role")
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
