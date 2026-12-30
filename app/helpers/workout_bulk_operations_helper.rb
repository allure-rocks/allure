# frozen_string_literal: true

module WorkoutBulkOperationsHelper
  OPERATION_STATUS_STYLES = {
    "draft" => [ "bg-secondary-lt", "edit" ],
    "queued" => [ "bg-secondary-lt", "clock" ],
    "processing" => [ "bg-info-lt", "loader" ],
    "completed" => [ "bg-success-lt", "check" ],
    "failed" => [ "bg-danger-lt", "x" ],
    "cancelled" => [ "bg-secondary-lt", nil ]
  }.freeze

  ITEM_STATUS_STYLES = {
    "queued" => [ "bg-secondary-lt", "clock" ],
    "modified" => [ "bg-success-lt", "check" ],
    "deleted" => [ "bg-success-lt", "check" ],
    "skipped" => [ "bg-warning-lt", "arrow-back-up" ],
    "failed" => [ "bg-danger-lt", "x" ],
    "cancelled" => [ "bg-secondary-lt", nil ]
  }.freeze

  def bulk_operation_status_badge(status)
    bulk_status_badge(status, "workouts.bulk.statuses", OPERATION_STATUS_STYLES)
  end

  def bulk_item_status_badge(status, operation)
    label = status == "modified" && operation == "delete" ? "deleted" : status
    bulk_status_badge(label, "workouts.bulk.item_statuses", ITEM_STATUS_STYLES)
  end

  def bulk_item_failure_label(code)
    t("workouts.bulk.item_failures.#{code}")
  end

  def bulk_operation_title(operation, count)
    t("workouts.bulk.review.titles.#{operation}", count:)
  end

  def bulk_operation_confirm_label(operation, count)
    t("workouts.bulk.review.confirm.#{operation}", count:)
  end

  def bulk_operation_notice_level(status)
    case status.to_s
    when "completed" then "success"
    when "failed" then "danger"
    else "warning"
    end
  end

  # « 45 activités modifiées, 3 ignorées »: what the operation did, without its
  # zeros, like the result of an import (DESIGN.md §3.5).
  def bulk_operation_summary(operation, counts)
    done = counts.fetch("modified", 0)
    parts = counted_parts("workouts.bulk.progress.parts",
      { operation => done, "skipped" => counts.fetch("skipped", 0),
        "failed" => counts.fetch("failed", 0), "cancelled" => counts.fetch("cancelled", 0) })
    return parts if done.positive?

    [ t("workouts.bulk.progress.nothing.#{operation}"), parts.presence ].compact.join(", ")
  end

  private

  def bulk_status_badge(status, scope, styles)
    classes, icon = styles.fetch(status.to_s, [ "bg-secondary-lt", nil ])
    label = t("#{scope}.#{status}")
    return tag.span(label, class: "badge #{classes}") unless icon

    tag.span(class: "badge #{classes}") do
      safe_join([ tag.i(class: "ti ti-#{icon} me-1"), label ])
    end
  end
end
