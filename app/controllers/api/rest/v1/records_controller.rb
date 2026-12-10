# frozen_string_literal: true

module Api
  module Rest
    module V1
      # The account's personal records (docs/dev/API.md), as `/me/records`
      # lists them: the classic records per sport and type, the best-effort
      # records per sport and standard distance, and the power records per
      # sport and standard duration.
      class RecordsController < BaseController
        require_scope "read"

        def index
          # The web page's read-time filter (docs/dev/POWER.md §6.3): a type
          # the sport cannot express never leaves, even when an older row still
          # sits in the table.
          records = current_user.records.includes(:sport, :workout).order(:sport_id, :record_type)
            .select { |record| Record.visible_type?(record.record_type, record.sport) }
          efforts = current_user.effort_records.includes(:sport, :workout).order(:sport_id, :distance_meters)
          powers = ordered_power_records(current_user.power_records.includes(:sport, :workout))
          render json: {
            records: records.map { record(it) },
            best_efforts: efforts.map { effort_record(it) },
            power_records: powers.map { power_record(it) }
          }
        end

        private

        def record(record)
          {
            sport: record.sport.slug,
            type: record.record_type,
            value: Formats.number(record.value),
            workout_id: record.workout&.to_param,
            achieved_at: Formats.time(record.workout_started_at)
          }
        end

        def effort_record(record)
          {
            sport: record.sport.slug,
            distance_key: record.distance_key,
            distance: Formats.number(record.distance_meters),
            elapsed_time: record.duration_seconds,
            workout_id: record.workout&.to_param,
            achieved_at: Formats.time(record.workout_started_at)
          }
        end

        def power_record(record)
          {
            sport: record.sport.slug,
            duration_key: record.duration_key,
            duration: record.duration_seconds,
            average_power: record.average_power,
            workout_id: record.workout&.to_param,
            achieved_at: Formats.time(record.workout_started_at)
          }
        end

        # Durations list in the frozen table order within each sport, not by
        # watts; a key the table no longer holds sorts last.
        def ordered_power_records(power_records)
          order = Allure::Power::Efforts::DURATIONS.map(&:key)
          power_records.sort_by { |record| [ record.sport.position, order.index(record.duration_key) || order.length ] }
        end
      end
    end
  end
end
