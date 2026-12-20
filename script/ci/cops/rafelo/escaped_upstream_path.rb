# frozen_string_literal: true

module RuboCop
  module Cop
    module Rafelo
      # Gateway paths are built from escaped segments (SEC-14).
      class EscapedUpstreamPath < Base
        MSG = "Rafelo/EscapedUpstreamPath: wrap each interpolated path segment in " \
              "ERB::Util.url_encode(...) or Rafelo::Core::UpstreamPath.segment(...) (SEC-14)."
        PATH_ARGUMENT = {
          get: 0, post: 0, put: 0, patch: 0, delete: 0, head: 0,
          request: 1, stream: 1
        }.freeze
        SEND_METHODS = %i[send public_send __send__].freeze
        WRAPPERS = {
          "ERB::Util" => "url_encode",
          "Rafelo::Core::UpstreamPath" => "segment"
        }.freeze

        def on_send(node)
          return unless gateway_call?(node)

          path = path_argument(node)
          return unless path&.dstr_type?
          return if path.children.all? { |child| child.str_type? || wrapped_interpolation?(child) }

          add_offense(path)
        end
        alias on_csend on_send

        private

        def gateway_call?(node)
          return false unless Matching.method_name(node.receiver) == "client"
          return false unless PATH_ARGUMENT.key?(effective_method(node)&.to_sym)

          node.each_ancestor(:class).any? do |klass|
            Matching.const_name(klass.parent_class) == "Rafelo::Core::Gateway"
          end
        end

        def effective_method(node)
          raw = node.method_name
          if SEND_METHODS.include?(raw)
            argument = node.arguments[0]
            return nil unless argument&.sym_type? || argument&.str_type?

            argument.value.to_s
          else
            raw.to_s
          end
        end

        def path_argument(node)
          index = PATH_ARGUMENT.fetch(effective_method(node).to_sym)
          index += 1 if SEND_METHODS.include?(node.method_name)
          node.arguments[index]
        end

        def wrapped_interpolation?(node)
          return false unless node.begin_type? && node.children.length == 1

          expression = node.children.first
          return false unless expression&.send_type? || expression&.csend_type?

          receiver = expression.receiver
          receiver&.const_type? && WRAPPERS[Matching.const_name(receiver)] == Matching.method_name(expression)
        end
      end
    end
  end
end
