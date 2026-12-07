defmodule HomeSolar.SolarEdge.GetSolarEdgeDailyDataJob do
  alias HomeSolar.SolarEdge.ApiClient
  alias HomeSolar.SolarEdge.MqttPublisher

  # This job will run every day and retrieve all daily data of the last 2 days
  def run() do
    today = Timex.now("Europe/Amsterdam") |> DateTime.to_date()
    start_time = today |> Date.add(-2) |> Timex.to_datetime("Europe/Amsterdam")
    end_time = Timex.to_datetime(today, "Europe/Amsterdam")

    ApiClient.get_daily_energy_data(start_time, end_time)
    |> Enum.filter(fn value -> Date.compare(value.date, today) == :lt end)
    |> then(&MqttPublisher.publish_daily_energy_data/1)
  end
end
