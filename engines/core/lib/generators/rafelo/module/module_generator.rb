# frozen_string_literal: true

require "json"
require_relative "../base/base_generator"
require_relative "../base/localized_copy"

module Rafelo
  module Generators
    class ModuleGenerator < BaseGenerator
      source_root File.expand_path("templates", __dir__)
      class_option :icon, type: :string, default: "folder"

      def create_module
        validate_name!
        raise Thor::Error, "icon must be one of #{icon_names.join(", ")}" unless icon_names.include?(options[:icon])

        with_rollback(root: root_path, remove_on_rollback: [ engine_dir ]) do
          write_engine
          write_package
          write_guides
          write_config
          write_frontend
          write_tests
          post_write unless options[:skip_post_write]
        end
        say "Created #{engine_dir} and regenerated the graph, aliases, contracts and catalogs.", :green
      end

      private

      def write_engine
        create_file "#{engine_dir}/#{gemspec_name}.gemspec", <<~RUBY
          require_relative "lib/#{app_ns_underscore}/#{name}/version"

          Gem::Specification.new do |spec|
            spec.name = "#{gemspec_name}"
            spec.version = #{namespace}::#{module_name}::VERSION
            spec.authors = [ "#{namespace}" ]
            spec.summary = "The #{name} product module of #{namespace}"
            spec.description = "The #{name} product module of #{namespace}."
            spec.files = Dir["lib/**/*", "app/**/*", "config/**/*", "db/**/*", "package.yml"]
            spec.require_paths = [ "lib" ]
          end
        RUBY
        create_file "#{engine_dir}/lib/#{app_ns_underscore}/#{name}/version.rb", <<~RUBY
          # frozen_string_literal: true

          module #{namespace}
            module #{module_name}
              VERSION = "0.1.0"
            end
          end
        RUBY
        create_file "#{engine_dir}/lib/#{app_ns_underscore}_#{name}.rb", "require \"#{app_ns_underscore}/#{name}/engine\"\n"
        create_file "#{engine_dir}/lib/#{app_ns_underscore}/#{name}/engine.rb", <<~RUBY
          # frozen_string_literal: true

          require "rails/engine"
          require "rafelo_core"

          module #{namespace}
            module #{module_name}
              class Engine < ::Rails::Engine
                isolate_namespace #{namespace}::#{module_name}

                initializer "#{app_ns_underscore}_#{name}.migration_paths" do |app|
                  config.paths["db/migrate"].expanded.each { |path| app.config.paths["db/migrate"] << path }
                end
              end
            end
          end
        RUBY
      end

      def write_package
        create_file "#{engine_dir}/package.yml", <<~YAML
          enforce_dependencies: strict
          enforce_privacy: strict
          public_path: app/public/
          dependencies:
            - engines/core
            - engines/design_system
        YAML
        create_file "#{engine_dir}/app/frontend/public/index.ts", "export const MODULE_NAME = \"#{name}\";\n"
        create_file "#{engine_dir}/config/routes.rb", <<~RUBY
          # frozen_string_literal: true

          #{namespace}::#{module_name}::Engine.routes.draw do
          end
        RUBY
        create_file "#{engine_dir}/config/module.rb", <<~RUBY
          # frozen_string_literal: true

          Rafelo::Core::Modules.register(
            key: :#{name},
            engine: #{namespace}::#{module_name}::Engine,
            path: "/#{name}",
            permission_prefixes: [ "#{name}" ],
            nav: { order: #{next_nav_order}, label_key: "#{name}.nav.title", icon: "#{options[:icon]}" }
          )
        RUBY
      end

      def write_guides
        create_file "#{engine_dir}/AGENTS.md", <<~MD
          # #{module_name} module

          Read the root AGENTS.md first. This module follows the app layering:
          pages render one screen, containers own hooks and state, components
          stay presentational, domain/ and forms/ are framework-free, and all
          user-facing copy lives in config/locales.
        MD
      end

      def write_config
        locales.each do |locale|
          title = LocalizedCopy.call(locale, name.humanize)
          create_file "#{engine_dir}/config/locales/#{locale}.yml", "#{locale}:\n  #{name}:\n    nav:\n      title: #{title.inspect}\n"
        end
        create_file "#{engine_dir}/config/errors.yml", "{}\n"
        # The manifest starts empty: the first page declares its resource and
        # actions (GEN-01, BE-03). A placeholder grant would give the module a
        # read capability and a nav entry no page checks.
        create_file "#{engine_dir}/config/permissions.yml", "#{name}: {}\n"
        create_file "#{engine_dir}/config/budgets.yml", "pages: {}\n"
        create_file "#{engine_dir}/config/ratchets.yml", <<~YAML
          eslint_disable: 0
          rubocop_disable: 0
          use_no_memo: 0
          skipped_tests: 0
          page_budget_overrides: 0
          legacy_table_prefixes: 0
          legacy_constants: 0
        YAML
        create_file "#{engine_dir}/config/contracts/.keep", ""
        create_file "#{engine_dir}/db/migrate/.keep", ""
        create_file "#{engine_dir}/app/public/#{app_ns_underscore}/#{name}/.keep", ""
        create_file "#{engine_dir}/spec/rails_helper.rb", "require_relative \"../../../spec/rails_helper\"\n"
        create_file "#{engine_dir}/spec/fixtures/upstream/.keep", ""
        create_file "#{engine_dir}/e2e/.keep", ""
      end

      def write_frontend
        %w[pages screens containers components hooks domain forms].each do |dir|
          create_file "#{engine_dir}/app/frontend/#{dir}/.keep", ""
        end
      end

      def write_tests
        create_file "#{engine_dir}/app/frontend/components/skeleton.test.tsx", <<~TSX
          import "@testing-library/jest-dom/vitest";
          import { render, screen } from "@testing-library/react";
          import { describe, expect, it } from "vitest";

          describe("#{name} skeleton", () => {
            it("renders", () => {
              render(<div data-testid="#{name}.skeleton" />);
              expect(screen.getByTestId("#{name}.skeleton")).toBeInTheDocument();
            });
          });
        TSX
        create_file "#{engine_dir}/app/frontend/domain/skeleton.test.ts", <<~TS
          import { describe, expect, it } from "vitest";

          describe("#{name} domain skeleton", () => {
            it("runs without a DOM", () => {
              expect(true).toBe(true);
            });
          });
        TS
        create_file "#{engine_dir}/vitest.config.mts", <<~TS
          import { fileURLToPath } from "node:url";
          import { defineConfig } from "vitest/config";

          import { engineAliases } from "../../config/frontend_aliases.mts";
          import { reactPlugins } from "../../config/frontend_react.mts";

          const setupFiles = [fileURLToPath(new URL("../../vitest.setup.ts", import.meta.url))];

          export default defineConfig({
            root: fileURLToPath(new URL(".", import.meta.url)),
            plugins: reactPlugins(),
            resolve: { alias: engineAliases },
            test: {
              projects: [
                {
                  test: {
                    name: "#{name}",
                    environment: "jsdom",
                    include: ["app/frontend/**/*.test.tsx", "app/frontend/**/hooks/**/*.test.ts"],
                    setupFiles,
                  },
                },
                {
                  test: {
                    name: "#{name}:node",
                    environment: "node",
                    include: ["app/frontend/**/*.test.ts"],
                    exclude: ["app/frontend/**/hooks/**"],
                  },
                },
              ],
            },
          });
        TS
      end

      def gemspec_name
        "#{app_ns_underscore}_#{name}"
      end

      def namespace
        Rails.application.class.module_parent_name
      end

      def app_ns_underscore
        namespace.gsub(/([a-z\d])([A-Z])/, '\\1_\\2').downcase
      end

      # The registry entry is plain data; compute the next order once, at
      # generation time, and write it as a literal (ARCH-06).
      def next_nav_order
        Rafelo::Core::Modules.all.filter_map { |entry| entry.nav[:order] }.max.to_i + 10
      end

      # FE-17: the generated map is the one icon-name source. A regex over the
      # component accepted an unrelated object key and missed a quoted name
      # (#1710, #2255).
      def icon_names
        path = Rails.root.join("engines/design_system/config/icon_names.json")
        raise Thor::Error, "the design-system icon map is missing; run npm run api:generate" unless File.file?(path)

        names = JSON.parse(File.read(path)).fetch("names")
        unless names.is_a?(Array) && names.any? && names.all? { |name| name.is_a?(String) }
          raise Thor::Error, "the design-system icon map is empty; run npm run api:generate"
        end

        names
      rescue JSON::ParserError, KeyError, TypeError
        raise Thor::Error, "the design-system icon map is unreadable; run npm run api:generate"
      end

      def locales
        Rafelo::Core::Locales.available.map(&:to_s)
      end
    end
  end
end
