# frozen_string_literal: true

# Yabeda metrics are process-global: counters and gauges accumulate across
# examples unless reset. Every example starts from an empty metric set and a
# cold snapshot cache, so assertions never depend on example order.
module YabedaHelpers
  def reset_yabeda!
    Yabeda.metrics.each_value do |metric|
      metric.values.clear if metric.respond_to?(:values)
    end
    reset_prometheus_registry!
    Metrics::Cache.reset!
  end

  # Clearing Yabeda's values does not clear the Prometheus client's stores.
  # Re-register the metrics in a fresh registry so counter values and the
  # database-backed export state start from the same empty state.
  def reset_prometheus_registry!
    adapter = Yabeda.adapters[:prometheus]
    return unless adapter

    registry = Prometheus::Client::Registry.new
    Prometheus::Client.instance_variable_set(:@registry, registry)
    adapter.instance_variable_set(:@registry, registry)
    Yabeda.metrics.each_value do |metric|
      metric.adapters.each_value do |metric_adapter|
        metric_adapter.register!(metric) if metric_adapter.equal?(adapter)
      end
    end
  end

  def metric_value(metric, labels = {})
    Yabeda.allure.public_send(metric).get(labels)
  end
end

RSpec.configure do |config|
  config.include YabedaHelpers
  config.before { reset_yabeda! }
end
