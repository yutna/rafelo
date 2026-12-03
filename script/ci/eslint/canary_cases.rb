# frozen_string_literal: true

# The ESLint canary paths and cases in one table. script/ci/eslint_canary runs
# them; script/ci/enforcement_canaries reads their `rules` to require a case for
# every discovered local rule, so a comment naming a rule cannot satisfy the
# meta-check (TS-07).
module Rafelo
  module ESLintCanary
    module_function

    def existing_path(root, *paths)
      paths.find { |path| File.exist?(File.join(root, path)) } ||
        abort("eslint_canary: none of #{paths.join(', ')} exists; checked 0")
    end

    def paths(root)
      {
        engine_page: existing_path(root, "engines/example_orders/app/frontend/pages/orders/index.tsx",
                                    "app/frontend/pages/home/index.tsx"),
        engine_test: existing_path(root, "app/frontend/components/page_heading.test.tsx"),
        engine_e2e: existing_path(root, "engines/example_orders/e2e/orders.spec.ts",
                                  "engines/design_system/e2e/catalog.spec.ts"),
        design_system: existing_path(root, "engines/design_system/app/frontend/button.tsx"),
        design_system_test: existing_path(root, "engines/design_system/app/frontend/date_field.test.tsx"),
        error_boundary: existing_path(root, "engines/design_system/app/frontend/error_boundary.tsx"),
        formatters: existing_path(root, "engines/design_system/app/frontend/formatters.ts"),
        page_resolver: existing_path(root, "app/frontend/lib/page_resolver.tsx"),
        layout: existing_path(root, "app/frontend/layouts/layout_root.tsx"),
        public_component: existing_path(root,
                                        "engines/example_customers/app/frontend/public/customer_badge.tsx",
                                        "app/frontend/components/component_catalog/primitives_section.tsx"),
        unit_test: existing_path(root, "app/frontend/components/page_heading.test.tsx"),
        core_domain: existing_path(root, "engines/core/app/frontend/domain/money.ts"),
        core_domain_test: existing_path(root, "engines/core/app/frontend/domain/money.test.ts"),
        dummy_schema: existing_path(root,
                                   "engines/core/spec/dummy_engine/app/frontend/pages/dummy/widgets.schema.ts"),
        use_ui_state: existing_path(root, "engines/core/app/frontend/lib/use_ui_state.ts"),
        icon_map: existing_path(root, "engines/design_system/app/frontend/icon.tsx"),
        home_page: existing_path(root, "app/frontend/pages/home/index.tsx")
      }
    end

    def cases(root)
      path = paths(root)
      [
        { name: "imports", fixture: "imports/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-imports" ] },
        { name: "tailwind-variants subpath", fixture: "imports/subpath_tailwind_variants/bad.tsx",
          path: path[:engine_page], rules: [ "no-restricted-imports" ] },
        { name: "tailwind-merge subpath", fixture: "imports/subpath_tailwind_merge/bad.tsx",
          path: path[:engine_page], rules: [ "no-restricted-imports" ] },
        { name: "lucide-react subpath", fixture: "imports/subpath_lucide_react/bad.tsx",
          path: path[:engine_page], rules: [ "no-restricted-imports" ] },
        { name: "state hooks", fixture: "state/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-imports", "no-restricted-properties" ] },
        { name: "usePage", fixture: "use_page/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-imports" ] },
        { name: "design_system Inertia imports", fixture: "design_system_inertia/bad.tsx",
          path: path[:design_system], rules: [ "no-restricted-imports" ] },
        { name: "formatting APIs", fixture: "formatting/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-syntax" ] },
        { name: "date getters", fixture: "dates/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-syntax" ] },
        { name: "import.meta.glob", fixture: "glob/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-syntax" ] },
        { name: "built URL template", fixture: "urls/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "fetch literal app path", fixture: "urls/fetch/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "fetch absolute URL", fixture: "urls/fetch_absolute/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "fetch protocol-relative URL", fixture: "urls/fetch_protocol_relative/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "fetch template", fixture: "urls/fetch_template/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "fetch concatenation", fixture: "urls/fetch_concat/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "fetch absolute concatenation", fixture: "urls/fetch_concat_absolute/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "member fetch", fixture: "urls/window_fetch/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "computed member fetch", fixture: "urls/fetch_computed_member/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "cast fetch", fixture: "urls/fetch_as_const/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "nested cast fetch", fixture: "urls/fetch_nested_cast/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "conditional fetch", fixture: "urls/fetch_conditional/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "logical fetch", fixture: "urls/fetch_logical/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "request fetch", fixture: "urls/fetch_request/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "new URL argument", fixture: "urls/new_url/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "member new URL", fixture: "urls/window_url/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "external new URL base", fixture: "urls/new_url_external_base/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "protocol-relative new URL base", fixture: "urls/new_url_external_base_protocol_relative/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "external new URL template base", fixture: "urls/new_url_external_base_template/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "external new URL cast base", fixture: "urls/new_url_external_base_cast/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "external new URL template cast base", fixture: "urls/new_url_external_base_template_cast/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "external new URL concatenated base", fixture: "urls/new_url_external_base_concat/bad.tsx",
          path: path[:engine_page], rules: [ "rafelo/no-built-url" ] },
        { name: "JSX href literal", fixture: "urls/jsx_href/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "JSX href template", fixture: "urls/jsx_href_template/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "JSX src template", fixture: "urls/jsx_src_template/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "JSX action literal", fixture: "urls/jsx_action/bad.tsx", path: path[:engine_page],
          rules: [ "rafelo/no-built-url" ] },
        { name: "page resolver fetch URL", fixture: "urls/fetch_page_resolver/bad.tsx",
          path: path[:page_resolver], rules: [ "rafelo/no-built-url" ] },
        { name: "formatter fetch URL", fixture: "urls/fetch_formatters/bad.tsx",
          path: path[:formatters], rules: [ "rafelo/no-built-url" ] },
        { name: "type exports", fixture: "type_exports/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-syntax" ] },
        { name: "readonly fields", fixture: "prefer_readonly/bad.ts", path: path[:core_domain],
          rules: [ "@typescript-eslint/prefer-readonly" ] },
        { name: "class components", fixture: "class_components/bad.tsx", path: path[:engine_page],
          rules: [ "no-restricted-syntax" ] },
        { name: "test selectors", fixture: "selectors/bad.tsx", path: path[:unit_test],
          rules: [ "no-restricted-syntax" ] },
        { name: "role query without a name", fixture: "selectors/bad_member.tsx",
          path: path[:unit_test], rules: [ "no-restricted-syntax" ], count: 1 },
        { name: "bare role query without a name", fixture: "selectors/bad_bare.tsx",
          path: path[:unit_test], rules: [ "no-restricted-syntax" ], count: 1 },
        { name: "hoisted role query name", fixture: "selectors/hoisted_literal.tsx",
          path: path[:unit_test], rules: [ "rafelo/no-hoisted-role-name" ], count: 1 },
        { name: "raw elements", fixture: "elements/bad.tsx", path: path[:engine_page],
          rules: [ "react/forbid-elements" ] },
        { name: "literal JSX copy", fixture: "jsx_literals/bad.tsx", path: path[:engine_page],
          rules: [ "react/jsx-no-literals" ] },
        { name: "literal public JSX copy", fixture: "jsx_literals/bad.tsx", path: path[:public_component],
          rules: [ "react/jsx-no-literals" ] },
        { name: "dangerous HTML", fixture: "danger/bad.tsx", path: path[:engine_page],
          rules: [ "react/no-danger" ] },
        { name: "filename case", fixture: "filename/bad.tsx",
          path: "engines/core/spec/dummy_engine/app/frontend/pages/dummy/PageHeadingBad.ts",
          rules: [ "unicorn/filename-case" ], write: true },
        { name: "import order", fixture: "sort_imports/bad.tsx", path: path[:engine_page],
          rules: [ "perfectionist/sort-imports" ] },
        { name: "disable description", fixture: "directives/bad.tsx", path: path[:engine_page],
          rules: [ "@eslint-community/eslint-comments/require-description" ] },
        { name: "Tailwind classes", fixture: "tailwind/bad.tsx", path: path[:engine_page],
          rules: [ "better-tailwindcss/no-unknown-classes" ] },
        { name: "skipped tests", fixture: "skip/bad.tsx", path: path[:engine_test],
          rules: [ "rafelo/skip-needs-issue" ], count: 16 },
        { name: "skip issue reference inside a title", fixture: "skip/issue_in_string.tsx",
          path: path[:engine_test], rules: [ "rafelo/skip-needs-issue" ], count: 1 },
        { name: "dummy engine schema", fixture: "urls/bad.tsx", path: path[:dummy_schema],
          rules: [ "rafelo/no-built-url" ] }
      ]
    end

    def legal_cases(root)
      path = paths(root)
      [
        { name: "engine imports", fixture: "imports/legal.tsx", path: path[:engine_page] },
        { name: "design_system tailwind subpaths", fixture: "imports/subpath_tailwind/legal.tsx",
          path: path[:design_system] },
        { name: "icon map lucide subpath", fixture: "imports/subpath_lucide_react/legal.tsx",
          path: path[:icon_map] },
        { name: "design_system state", fixture: "state/legal.tsx", path: path[:design_system_test] },
        { name: "layout usePage", fixture: "use_page/legal.tsx", path: path[:layout] },
        { name: "design_system Inertia allow-list", fixture: "design_system_inertia/legal.tsx",
          path: path[:design_system] },
        { name: "formatters", fixture: "formatting/legal.ts", path: path[:formatters] },
        { name: "domain date getters", fixture: "dates/legal.ts", path: path[:core_domain] },
        { name: "page resolver glob", fixture: "glob/legal.ts", path: path[:page_resolver] },
        { name: "test URLs", fixture: "urls/legal.ts", path: path[:engine_e2e] },
        { name: "allowed kernel fetch URL", fixture: "urls/fetch/legal.tsx",
          path: path[:engine_page] },
        { name: "allowed kernel fetch template", fixture: "urls/fetch_template/legal.tsx",
          path: path[:engine_page] },
        { name: "server-built new URL", fixture: "urls/new_url/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL", fixture: "urls/new_url_asset/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL template", fixture: "urls/new_url_asset_template/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL cast", fixture: "urls/new_url_asset_cast/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL interpolation", fixture: "urls/new_url_asset_interpolation/legal.tsx",
          path: path[:engine_page] },
        { name: "relative fetch", fixture: "urls/fetch_relative/legal.tsx", path: path[:engine_page] },
        { name: "relative fetch concatenation", fixture: "urls/fetch_relative_concat/legal.tsx",
          path: path[:engine_page] },
        { name: "relative fetch cast", fixture: "urls/fetch_relative_cast/legal.tsx",
          path: path[:engine_page] },
        { name: "same-origin new URL template base", fixture: "urls/new_url_base_app_template/legal.tsx",
          path: path[:engine_page] },
        { name: "interpolated new URL base", fixture: "urls/new_url_base_interpolation/legal.tsx",
          path: path[:engine_page] },
        { name: "module new URL template base", fixture: "urls/new_url_base_module_template/legal.tsx",
          path: path[:engine_page] },
        { name: "JSX href from props", fixture: "urls/jsx_href_variable/legal.tsx",
          path: path[:engine_page] },
        { name: "JSX href template from props", fixture: "urls/jsx_href_template_variable/legal.tsx",
          path: path[:engine_page] },
        { name: "server-built fetch template", fixture: "urls/fetch_template_variable/legal.tsx",
          path: path[:engine_page] },
        { name: "server-built fetch href", fixture: "urls/fetch_variable/legal.tsx",
          path: path[:engine_page] },
        { name: "translated JSX copy", fixture: "jsx_literals/legal.tsx",
          path: path[:engine_page] },
        { name: "translated public JSX copy", fixture: "jsx_literals/legal.tsx",
          path: path[:public_component] },
        { name: "literal test fixture", fixture: "jsx_literals/test_legal.tsx",
          path: path[:unit_test] },
        { name: "module asset new URL", fixture: "urls/new_url_asset/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL template", fixture: "urls/new_url_asset_template/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL cast", fixture: "urls/new_url_asset_cast/legal.tsx",
          path: path[:engine_page] },
        { name: "module asset new URL interpolation", fixture: "urls/new_url_asset_interpolation/legal.tsx",
          path: path[:engine_page] },
        { name: "server-built fetch template", fixture: "urls/fetch_template_variable/legal.tsx",
          path: path[:engine_page] },
        { name: "server-built fetch href", fixture: "urls/fetch_variable/legal.tsx",
          path: path[:engine_page] },
        { name: "error boundary class", fixture: "class_components/legal.tsx",
          path: path[:error_boundary] },
        { name: "readonly fields legal", fixture: "prefer_readonly/legal.ts", path: path[:core_domain] },
        { name: "role and test id selectors", fixture: "selectors/legal.tsx", path: path[:unit_test] },
        { name: "role query name from the i18n helper", fixture: "selectors/helper_name.tsx",
          path: path[:unit_test] },
        { name: "role query parameter shadows a hoisted literal",
          fixture: "selectors/scoped_parameter.tsx", path: path[:unit_test] },
        { name: "design_system raw elements", fixture: "elements/legal.tsx",
          path: path[:design_system] },
        { name: "safe HTML", fixture: "danger/legal.tsx", path: path[:engine_page] },
        { name: "filename case legal", fixture: "filename/legal.tsx", path: path[:engine_page] },
        { name: "import order legal", fixture: "sort_imports/legal.tsx", path: path[:engine_page] },
        { name: "disable description legal", fixture: "directives/legal.tsx",
          path: path[:engine_page] },
        { name: "known Tailwind classes", fixture: "tailwind/legal.tsx", path: path[:engine_page] },
        { name: "skips with issues", fixture: "skip/legal.tsx", path: path[:engine_test] },
        { name: "prose that names a skip", fixture: "skip/prose.tsx", path: path[:engine_test] }
      ]
    end

    def print_config(root)
      path = paths(root)
      [
        {
          path: path[:engine_page],
          imports: { names: [ "react", "@inertiajs/react" ],
                     groups: [ "../*", "react-router*", "@engines/*", "lucide-react",
                               "lucide-react/*", "react-aria-components", "tailwind-variants",
                               "tailwind-variants/*", "tailwind-merge", "tailwind-merge/*" ] },
          import_names: { "react" => %w[useState useReducer useActionState useOptimistic] },
          properties: :on,
          syntax: { include: [ "Intl", "toFixed", "getFullYear", "property.name='glob'",
                               "ExportDefaultDeclaration", "superClass.name",
                               "superClass.property.name" ] },
          url_rule: :on,
          forbid_elements: :on,
          jsx_no_literals: :on
        },
        {
          path: path[:design_system],
          imports: { names: [ "@inertiajs/react" ], absent_names: [ "react" ],
                     groups: [ "@engines/*", "lucide-react" ],
                     absent_groups: [ "react-aria-components", "tailwind-variants",
                                      "tailwind-variants/*", "tailwind-merge",
                                      "tailwind-merge/*" ] },
          properties: :off,
          syntax: { include: [ "Intl", "ExportDefaultDeclaration", "superClass.name" ] },
          url_rule: :on,
          forbid_elements: :off,
          jsx_no_literals: :off
        },
        {
          path: path[:use_ui_state],
          imports: { names: [ "@inertiajs/react" ], absent_names: [ "react" ] },
          properties: :off,
          url_rule: :on
        },
        {
          path: path[:layout],
          imports: { names: [ "react" ], absent_names: [ "@inertiajs/react" ] },
          url_rule: :on,
          jsx_no_literals: :on
        },
        {
          path: path[:public_component],
          url_rule: :on,
          jsx_no_literals: :on
        },
        {
          path: path[:page_resolver],
          imports: { names: [ "react" ], absent_names: [ "@inertiajs/react" ],
                     absent_groups: [ "@engines/*" ] },
          syntax: { include: [ "ExportDefaultDeclaration", "getFullYear" ],
                    exclude: [ "property.name='glob'" ] },
          url_rule: :on
        },
        {
          path: path[:core_domain],
          syntax: { include: [ "Intl", "property.name='glob'" ],
                    exclude: [ "getFullYear" ] },
          url_rule: :on,
          prefer_readonly: :on
        },
        {
          path: path[:formatters],
          syntax: { include: [ "property.name='glob'" ],
                    exclude: [ "Intl", "toFixed", "getFullYear" ] },
          url_rule: :on
        },
        {
          path: path[:error_boundary],
          syntax: { include: [ "Intl", "ExportDefaultDeclaration" ], exclude: [ "superClass.name" ] },
          url_rule: :on
        },
        {
          path: path[:icon_map],
          imports: { names: [ "@inertiajs/react" ], absent_groups: [ "lucide-react" ] },
          url_rule: :on
        },
        {
          path: path[:unit_test],
          imports: { names: [ "react" ] },
          syntax: { include: [ "ByRole", "Property[key.name='name']",
                               ":not(:has(Property[key.name='name']))", "ExportDefaultDeclaration" ] },
          url_rule: :off,
          skip_rule: :on,
          jsx_no_literals: :off
        },
        {
          path: path[:engine_e2e],
          syntax: { include: [ "ByRole" ] },
          url_rule: :off,
          skip_rule: :on
        },
        {
          path: path[:core_domain_test],
          syntax: { include: [ "ByRole" ], exclude: [ "getFullYear" ] },
          url_rule: :off,
          skip_rule: :on
        },
        {
          path: path[:design_system_test],
          imports: { absent_names: [ "react" ] },
          properties: :off,
          syntax: { include: [ "ByRole" ] },
          url_rule: :off,
          skip_rule: :on
        },
        {
          path: path[:home_page],
          imports: { names: [ "react", "@inertiajs/react" ], groups: [ "@engines/*" ] },
          syntax: { include: [ "ExportDefaultDeclaration" ] },
          url_rule: :on,
          forbid_elements: :on,
          jsx_no_literals: :on
        },
        {
          path: path[:dummy_schema],
          imports: { names: [ "react" ], groups: [ "../*" ] },
          properties: :on,
          syntax: { include: [ "Intl", "property.name='glob'" ] },
          url_rule: :on,
          prefer_readonly: :on
        }
      ]
    end
  end
end
