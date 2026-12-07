defmodule HomeSolar.SolarEdge.GetSolarEdgeQuarterDataJob do
  alias HomeSolar.SolarEdge.ApiClient
  alias HomeSolar.SolarEdge.MqttPublisher

  # This job will run every hour and retrieve all quarter data of the last 12 hours,
  # which also picks up values that SolarEdge reported late
  def run() do
    now = Timex.now()

    ApiClient.get_quarter_energy_data(Timex.shift(now, hours: -12), now)
    |> then(&MqttPublisher.publish_quarter_energy_data/1)
  end
end
