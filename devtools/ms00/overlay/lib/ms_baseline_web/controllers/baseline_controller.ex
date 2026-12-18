defmodule MsBaselineWeb.BaselineController do
  use MsBaselineWeb, :controller

  alias MsBaseline.Repo

  def index(conn, _params) do
    %{rows: rows} = Repo.query!("SELECT body FROM baseline_entries ORDER BY id")
    render(conn, :index, entries: Enum.map(rows, &hd/1))
  end

  # This controller exists only in the disposable baseline app.
  def interrupt_status(conn, _params) do
    text(conn, :persistent_term.get({__MODULE__, :pending_write}, "idle"))
  end

  def create(conn, %{"entry" => "interrupted-" <> _ = entry, "mode" => "interrupt"})
      when byte_size(entry) <= 160 do
    Repo.transaction(
      fn ->
        Repo.query!("INSERT INTO baseline_entries (body) VALUES (?)", [entry])
        :persistent_term.put({__MODULE__, :pending_write}, entry)
        Process.sleep(30_000)
        Repo.rollback(:test_timeout)
      end,
      timeout: 35_000
    )

    :persistent_term.erase({__MODULE__, :pending_write})
    send_resp(conn, 409, "Test transaction rolled back")
  end

  def create(conn, %{"entry" => entry}) when is_binary(entry) do
    value = String.trim(entry)

    if value != "" and byte_size(value) <= 160 do
      Repo.query!("INSERT INTO baseline_entries (body) VALUES (?)", [value])
      conn |> put_status(:see_other) |> redirect(to: ~p"/baseline")
    else
      conn |> put_status(:unprocessable_entity) |> text("Invalid baseline entry")
    end
  end

  def native_probe(conn, %{"nonce" => nonce})
      when is_binary(nonce) and byte_size(nonce) in 1..80 do
    case MobileNative.request("baseline_probe", "echo", %{"nonce" => nonce}, timeout: 4_000) do
      {:ok, id} ->
        receive do
          {:native_result, ^id, {:ok, value}} ->
            json(conn, value)

          {:native_result, ^id, {:error, reason}} ->
            conn |> put_status(503) |> text(inspect(reason))
        after
          5_000 -> send_resp(conn, 504, "native probe timed out")
        end

      {:error, reason} ->
        conn |> put_status(503) |> text(inspect(reason))
    end
  end
end
