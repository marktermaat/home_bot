defmodule HomeSolar.SolarEdge.GetSolarEdgeTelemetryDataJob do
  alias HomeSolar.SolarEdge.ApiClient
  alias HomeSolar.SolarEdge.MqttPublisher

  # This job will run every hour and retrieve all telemetry data of the last 12 hours
  def run() do
    now = Timex.now()

    ApiClient.get_telemetry_data(Timex.shift(now, hours: -12), now)
    |> then(&MqttPublisher.publish_telemetry_data/1)
  end
end
