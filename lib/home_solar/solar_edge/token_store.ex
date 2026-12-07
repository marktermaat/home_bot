defmodule HomeSolar.SolarEdge.TokenStore do
  @moduledoc """
  Keeps the OAuth access token for the SolarEdge Monitoring API V2 and gets a new one
  with the refresh token when it expires.

  SolarEdge can return a new refresh token on every refresh, so the latest one is saved in
  the data path. It is only used while the configured refresh token is unchanged; configuring
  a new refresh token (after authorizing again) takes precedence over the saved one.
  """
  use GenServer

  @token_url "https://monitoringapi.solaredge.com/v2/oauth2/token"
  @expiry_margin_seconds 60

  def start_link(_args) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  end

  @spec access_token() :: {:ok, String.t()} | {:error, String.t()}
  def access_token, do: GenServer.call(__MODULE__, :access_token, 30_000)

  @doc "Forget the current access token, so the next call gets a new one"
  def invalidate, do: GenServer.cast(__MODULE__, :invalidate)

  @impl true
  def init(nil), do: {:ok, %{access_token: nil, expires_at: nil}}

  @impl true
  def handle_call(:access_token, _from, state) do
    if valid?(state) do
      {:reply, {:ok, state.access_token}, state}
    else
      case refresh() do
        {:ok, new_state} -> {:reply, {:ok, new_state.access_token}, new_state}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    end
  end

  @impl true
  def handle_cast(:invalidate, state), do: {:noreply, %{state | access_token: nil}}

  defp valid?(%{access_token: nil}), do: false
  defp valid?(%{expires_at: nil}), do: true
  defp valid?(%{expires_at: expires_at}), do: DateTime.compare(DateTime.utc_now(), expires_at) == :lt

  defp refresh do
    HTTPoison.start()

    body =
      {:form,
       [
         grant_type: "refresh_token",
         refresh_token: refresh_token(),
         client_id: client_id(),
         client_secret: client_secret()
       ]}

    case HTTPoison.post(@token_url, body, [{"Accept", "application/json"}], recv_timeout: 15_000) do
      {:ok, %HTTPoison.Response{status_code: 200, body: response_body}} ->
        response = Jason.decode!(response_body)

        if response["refresh_token"], do: save_refresh_token(response["refresh_token"])

        {:ok,
         %{access_token: Map.fetch!(response, "access_token"), expires_at: expires_at(response["expires_in"])}}

      {:ok, %HTTPoison.Response{status_code: status_code, body: response_body}} ->
        {:error, "SolarEdge token refresh failed with HTTP #{status_code}: #{response_body}"}

      {:error, error} ->
        {:error, "SolarEdge token refresh failed: #{inspect(error)}"}
    end
  end

  defp expires_at(nil), do: nil

  defp expires_at(expires_in) do
    DateTime.add(DateTime.utc_now(), expires_in - @expiry_margin_seconds, :second)
  end

  defp refresh_token do
    configured = configured_refresh_token()

    case File.read(token_file()) do
      {:ok, contents} ->
        case Jason.decode(contents) do
          {:ok, %{"configured" => ^configured, "current" => current}} -> current
          _ -> configured
        end

      {:error, _} ->
        configured
    end
  end

  defp save_refresh_token(refresh_token) do
    File.mkdir_p!(data_path())

    contents = Jason.encode!(%{configured: configured_refresh_token(), current: refresh_token})
    File.write!(token_file(), contents)
  end

  defp token_file, do: data_path() <> "/solar_edge_token.json"
  defp data_path, do: Application.fetch_env!(:home_bot, :data_path)
  defp client_id, do: Application.fetch_env!(:home_bot, :solar_edge_client_id)
  defp client_secret, do: Application.fetch_env!(:home_bot, :solar_edge_client_secret)
  defp configured_refresh_token, do: Application.fetch_env!(:home_bot, :solar_edge_refresh_token)
end
