# frozen_string_literal: true

# A power-led virtual sport's speed is a game output (docs/dev/POWER.md §6.3):
# its standard-distance best efforts and its `AS`/`MS` records stop existing.
# The condition is `Sport#power_led?` — virtual and displayed as speed. The
# rows are deleted here in one statement per table, so a release needs no
# administrator-run backfill and emits no webhook; nothing derives from them,
# and the best-efforts rebuild clears any later row itself. Existing
# publications keep their frozen markers.
class PurgePowerLedSpeedRecords < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    sports = "SELECT id FROM sports WHERE virtual AND pace_speed_display = 'speed'"
    execute "DELETE FROM best_efforts WHERE sport_id IN (#{sports})"
    execute "DELETE FROM effort_records WHERE sport_id IN (#{sports})"
    execute "DELETE FROM records WHERE sport_id IN (#{sports}) AND record_type IN ('AS', 'MS')"
  end

  def down
    # Derived-data reconciliation has no inverse: a rebuild recreates what the
    # sport still records.
  end
end
