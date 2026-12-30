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

        def checkable?(object, attribute)
          attribute = attribute.to_sym
          return true if Summary::CHECKABLE_ATTRIBUTES.include?(attribute) || Summary::RADIO_ATTRIBUTES.include?(attribute)
          return false unless object&.respond_to?(:class) && object.class.respond_to?(:columns_hash)

          object.class.columns_hash[attribute.to_s]&.type == :boolean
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

    class Summary
      Entry = Data.define(:message, :target_id)

      CHECKABLE_ATTRIBUTES = %i[
        active is_active commute records_excluded game_distance auto_sync positioned_only
        auto_publish auto_publish_exclude_commute auto_publish_acknowledged remove_avatar
        gravatar_opt_in funding_badge_hidden count_game_distance smooth_tracks ai_enabled
        ai_summary_with_description elevation_enrichment_enabled weather_enrichment_enabled
        acknowledged discoverable events scopes settings auto_publish_excluded_sports
        equipment_ids week_start
      ].freeze
      RADIO_ATTRIBUTES = %i[
        mcp_geometry theme route_image_theme unit_system leaderboard_category
        profile_statistics_metric profile_record_sport record_sport
      ].freeze
      NON_FIELD_ATTRIBUTES = %i[center].freeze
      DERIVED_ATTRIBUTES = { center: %i[latitude longitude] }.freeze

      def initialize(form: nil, errors: nil, field_ids: {})
        @form = form
        @errors = errors || form&.object&.errors
        @object = form&.object || (@errors.objects.first&.base if @errors.respond_to?(:objects))
        @field_ids = field_ids
      end

      def entries
        return array_entries if @errors.is_a?(Array)
        return [] unless @errors.respond_to?(:map)

        seen = Set.new
        @errors.filter_map do |error|
          attribute = error.attribute.to_sym
          next if suppressed_derived_error?(attribute)

          key = if attribute == :base || NON_FIELD_ATTRIBUTES.include?(attribute)
            [ attribute, error.full_message ]
          else
            Field.field_attribute(@object, attribute)
          end
          next if seen.include?(key)

          seen << key
          message = attribute == :base ? error.full_message : Field.full_message_for_error(@object, error)
          Entry.new(message:, target_id: target_for(attribute))
        end
      end

      private

      def array_entries
        @errors.uniq.map do |message|
          Entry.new(message:, target_id: @field_ids[:file] || @field_ids[:base])
        end
      end

      def suppressed_derived_error?(attribute)
        return false unless DERIVED_ATTRIBUTES.key?(attribute) && @object&.respond_to?(:errors)

        DERIVED_ATTRIBUTES.fetch(attribute).any? { |source| @object.errors[source].present? }
      end

      def target_for(attribute)
        return if attribute == :base || NON_FIELD_ATTRIBUTES.include?(attribute)

        field = Field.field_attribute(@object, attribute)
        return @field_ids[attribute] if @field_ids.key?(attribute)
        return @field_ids[field] if @field_ids.key?(field)
        return if @form.nil? || Field.checkable?(@object, attribute)

        Field.field_id(@form, field)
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
