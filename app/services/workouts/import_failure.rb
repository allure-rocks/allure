# frozen_string_literal: true

module Workouts
  # The reason a failed import stores, which the member reads on the import
  # page, in the archive e-mail and in the API: never the text of an exception
  # that was not written for them (docs/dev/DESIGN.md §11.2). The technical
  # cause goes to the log instead.
  module ImportFailure
    # Their messages are already translated for the member. Their `cause`, when
    # they wrap one, is the detail an operator needs.
    MEMBER_ERRORS = [ ArchiveReader::Error, StravaArchiveManualEntry::Unreadable ].freeze

    # `reraised:` says the caller raises the error again, so the failed job
    # records it; an error swallowed here is reported instead.
    def self.reason(error, batch:, component:, entry: nil, reraised: false)
      if MEMBER_ERRORS.any? { |type| error.is_a?(type) }
        log(error.cause, batch:, entry:) if error.cause
        return error.message
      end

      log(error, batch:, entry:)
      unless reraised
        Rails.error.report(error, handled: true,
                                  context: { component:, batch_id: batch.id, entry_id: entry&.id }.compact)
      end
      # The locale is explicit: a job's last resort runs outside `with_locale`.
      I18n.t("workouts.batch_import.errors.unexpected", locale: batch.user.locale)
    end

    # An exception message can carry text from an uploaded file, so it may not
    # start a forged log line, and logging never turns a failure into a crash.
    def self.log(error, batch:, entry:)
      Rails.logger.warn("workout import failed: batch #{batch.id}#{", entry #{entry.id}" if entry}: " \
                        "#{error.class.name}: #{Importer.log_text(error.message, 500)}")
    rescue StandardError
      nil
    end
    private_class_method :log
  end
end
