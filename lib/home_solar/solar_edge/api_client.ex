defmodule HomeSolar.SolarEdge.ApiClient do
  @moduledoc """
  Client for the SolarEdge Monitoring API V2. Every call costs one API credit,
  and the free tier allows 2000 credits per month.
  """
  use Retry

  alias HomeSolar.SolarEdge.EnergyValue
  alias HomeSolar.SolarEdge.EnergyDayValue
  alias HomeSolar.SolarEdge.TelemetryValue
  alias HomeSolar.SolarEdge.TokenStore

  @spec get_quarter_energy_data(DateTime.t(), DateTime.t()) :: [%EnergyValue{}]
  def get_quarter_energy_data(from, to) do
    get!("/energy", resolution: "QUARTER_HOUR", unit: "WH", from: instant(from), to: instant(to))
    |> Map.fetch!("values")
    |> Enum.map(&to_energy_value/1)
  end

  @spec get_daily_energy_data(DateTime.t(), DateTime.t()) :: [%EnergyDayValue{}]
  def get_daily_energy_data(from, to) do
    get!("/energy", resolution: "DAY", unit: "WH", from: instant(from), to: instant(to))
    |> Map.fetch!("values")
    |> Enum.map(&to_energy_day_value/1)
  end

  @spec get_telemetry_data(DateTime.t(), DateTime.t()) :: [%TelemetryValue{}]
  def get_telemetry_data(from, to) do
    get!("/inverters/telemetry", resolution: "QUARTER_HOUR", from: instant(from), to: instant(to))
    |> Map.fetch!("inverters")
    |> Map.fetch!(inverter_serial_number())
    |> to_telemetry_values()
  end

  defp to_energy_value(record) do
    %EnergyValue{timestamp: convert_timestamp(record["timestamp"]), value: record["value"]}
  end

  defp to_energy_day_value(record) do
    %EnergyDayValue{date: convert_date(record["timestamp"]), value: record["value"]}
  end

  defp to_telemetry_values(inverter) do
    voltages = Map.new(inverter["voltage"]["values"], &{&1["timestamp"], &1["value"]})

    Enum.map(inverter["power"]["values"], fn record ->
      %TelemetryValue{
        timestamp: convert_timestamp(record["timestamp"]),
        current_power: record["value"],
        ac_voltage: voltages[record["timestamp"]],
        # The V2 API no longer reports the inverter mode
        inverter_mode: nil
      }
    end)
  end

  # The API returns timestamps with an offset, which are stored as local time
  defp convert_timestamp(timestamp) do
    {:ok, datetime, _offset} = DateTime.from_iso8601(timestamp)

    datetime
    |> Timex.Timezone.convert("Europe/Amsterdam")
    |> DateTime.to_naive()
  end

  defp convert_date(timestamp) do
    timestamp
    |> convert_timestamp()
    |> NaiveDateTime.to_date()
  end

  # The API only accepts UTC instants, like 2026-12-07T06:00:00Z
  defp instant(datetime) do
    datetime
    |> Timex.Timezone.convert("Etc/UTC")
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  defp host, do: "https://monitoringapi.solaredge.com/v2"
  defp site_id, do: "2549602"
  defp inverter_serial_number, do: "7403C8B5-F4"

  defp get!(path, params) do
    uri = "#{host()}/sites/#{site_id()}#{path}?#{URI.encode_query(params)}"

    case call(uri) do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        Jason.decode!(body)

      {:ok, %HTTPoison.Response{status_code: 401, body: body}} ->
        TokenStore.invalidate()
        raise "SolarEdge API call #{path} was not authorized (HTTP 401): #{body}"

      {:ok, %HTTPoison.Response{status_code: status_code, body: body}} ->
        raise "SolarEdge API call #{path} failed with HTTP #{status_code}: #{body}"

      {:error, error} ->
        raise "SolarEdge API call #{path} failed: #{inspect(error)}"
    end
  end

  defp call(uri) do
    HTTPoison.start()

    headers = [{"Accept", "application/json"}, {"Authorization", "Bearer #{access_token!()}"}]

    retry with: constant_backoff(1000) |> Stream.take(10) do
      HTTPoison.get(uri, headers, recv_timeout: 15000)
    after
      result -> result
    else
      error -> error
    end
  end

  defp access_token! do
    case TokenStore.access_token() do
      {:ok, access_token} -> access_token
      {:error, reason} -> raise reason
    end
  end
end
