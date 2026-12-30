# frozen_string_literal: true

require "nokogiri"

module Allure
  # Rails' field error hook and the form summary share these mappings. Keeping
  # them here also makes the association rule usable without a form builder.
  module FormErrors
    class Field
      class << self
        def call(html_tag, tag)
          new(tag).call(html_tag)
        end

        def error?(object, attribute)
          return false unless object&.respond_to?(:errors)

          object.errors[message_attribute(object, attribute)].present?
        end

        def message_attribute(object, attribute)
          reflection = belongs_to_reflection(object, attribute)
          reflection ? reflection.name : attribute
        end

        def field_attribute(object, attribute)
          reflection = reflections(object).find { |candidate| candidate.name.to_s == attribute.to_s }
          reflection ? reflection.foreign_key : attribute
        end

        def full_message(object, attribute)
          object.errors.full_messages_for(message_attribute(object, attribute)).first
        end

        def full_message_for_error(object, error)
          attribute = message_attribute(object, error.attribute)
          return error.full_message if attribute.to_s == error.attribute.to_s

          object.errors.full_message(attribute, error.message)
        end

        def field_id(form, attribute)
          form.field_id(field_attribute(form.object, attribute))
        end

        private

        def belongs_to_reflection(object, attribute)
          reflections(object).find do |reflection|
            [ reflection.name.to_s, reflection.foreign_key.to_s ].include?(attribute.to_s)
          end
        end

        def reflections(object)
          return [] unless object&.respond_to?(:class) && object.class.respond_to?(:reflect_on_all_associations)

          object.class.reflect_on_all_associations(:belongs_to)
        end
      end

      def initialize(tag)
        @tag = tag
      end

      def call(html_tag)
        fragment = Nokogiri::HTML5.fragment(html_tag)
        node = fragment.element_children.first
        return html_tag unless node && input?(node)
        return html_tag if node.name == "label" || hidden?(node)

        attribute = method_name
        return html_tag unless self.class.error?(object, attribute)

        message = self.class.full_message(object, attribute)
        return html_tag unless message

        add_invalid(node)
        return fragment.to_html.html_safe if checkable?(node)

        field_id = node["id"] || generated_field_id
        return html_tag unless field_id

        error_id = "#{field_id}_error"
        describedby = node["aria-describedby"].to_s.split(/\s+/).reject(&:empty?)
        describedby << error_id unless describedby.include?(error_id)
        node["aria-describedby"] = describedby.join(" ")
        node.after(feedback(fragment.document, error_id, message))
        fragment.to_html.html_safe
      end

      private

      def object = @tag.object

      def method_name
        @tag.respond_to?(:method_name) ? @tag.method_name : @tag.instance_variable_get(:@method_name)
      end

      def input?(node)
        %w[input select textarea].include?(node.name)
      end

      def hidden?(node)
        node.name == "input" && node["type"].to_s == "hidden"
      end

      def checkable?(node)
        node.name == "input" && %w[checkbox radio].include?(node["type"].to_s)
      end

      def add_invalid(node)
        classes = node["class"].to_s.split(/\s+/).reject(&:empty?)
        classes << "is-invalid" unless classes.include?("is-invalid")
        node["class"] = classes.join(" ")
        node["aria-invalid"] = "true"
      end

      def generated_field_id
        template = @tag.instance_variable_get(:@template_object)
        object_name = @tag.instance_variable_get(:@object_name)
        template&.field_id(object_name, method_name)
      end

      def feedback(document, id, message)
        node = Nokogiri::XML::Node.new("div", document)
        node["class"] = "invalid-feedback"
        node["id"] = id
        node.content = message
        node
      end
    end

    # Rails only invokes the proc when the tag's own attribute has an error.
    # Resolve belongs_to errors through the same mapping before that check.
    module Tag
      private

      def object_has_errors?
        object.respond_to?(:errors) && Allure::FormErrors::Field.error?(object, instance_variable_get(:@method_name))
      end
    end
  end
end
