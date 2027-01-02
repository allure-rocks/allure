# frozen_string_literal: true

# Counts the SQL statements a block issues, for N+1 guards: a list rendered
# with two items and with twelve must cost the same number of queries.
# Schema reads and query-cache hits are not statements. Each count starts from
# an empty query cache: an example runs inside the Rails executor, whose cache
# outlives a request, so a page already loaded would seem to cost nothing.
module QueryCounting
  def count_queries
    ActiveRecord::Base.clear_query_caches_for_current_thread
    count = 0
    counter = lambda do |_name, _start, _finish, _id, payload|
      next if payload[:name] == "SCHEMA" || payload[:cached]

      count += 1
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end
end

RSpec.configure do |config|
  config.include QueryCounting
end
