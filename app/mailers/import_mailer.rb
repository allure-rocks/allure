# frozen_string_literal: true

# The end of a Strava archive import (docs/dev/STRAVA-ARCHIVE.md): a whole
# history takes minutes to import and hours to enrich, so the account is told
# by mail when its archive is done, or why it failed. No other import mails.
# Localized to the account, since the mail is queued.
class ImportMailer < ApplicationMailer
  helper WorkoutImportsHelper, CountsHelper

  def strava_archive_finished(batch)
    @user = batch.user
    @batch = batch
    I18n.with_locale(@user.locale) do
      mail subject: I18n.t("import_mailer.strava_archive_finished.#{batch.status}.subject"), to: @user.email_address
    end
  end
end
