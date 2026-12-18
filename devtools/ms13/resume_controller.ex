defmodule MsBaselineWeb.ResumeFixtureController do
  use MsBaselineWeb, :controller

  alias MsBaseline.{MobileResumeContract, MobileResumeStore, Repo}

  @scope %{account_id: "ms13-account-alpha", session_id: "ms13-public-fixture-epoch"}
  @fields ["title"]

  def index(conn, params) do
    scope = if params["scope"] == "other", do: %{@scope | account_id: "another"}, else: @scope
    version = if params["schema"] == "new", do: 2, else: 1

    {outcome, key, count, draft} =
      case MobileResumeStore.load(state_path(), scope, version, @fields, Jason) do
        {:ok, %{draft: draft, pending_key: pending}} when is_binary(pending) ->
          count = count_rows(pending)

          lookup =
            case count do
              0 -> {:not_committed, pending}
              1 -> {:committed, pending}
              _ -> :unknown
            end

          {MobileResumeContract.write_outcome(lookup, pending, true), pending, count,
           draft["title"]}

        _ ->
          {:safe_screen, "", 0, ""}
      end

    # Only fixed fixture values and a strictly validated key are exposed.
    escape = fn value ->
      value |> to_string() |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
    end

    marker = :crypto.strong_rand_bytes(12) |> Base.url_encode64(padding: false)
    :persistent_term.put({__MODULE__, :last_marker}, marker)
    csrf = Plug.CSRFProtection.get_csrf_token()

    html(conn, """
    <!doctype html>
    <html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head>
    <body>
      <main id="resume-state" data-outcome="#{outcome}" data-key="#{escape.(key)}" data-rows="#{count}">
        <h1>MobileSetup resume fixture</h1>
        <p id="outcome">#{escape.(status(outcome))}</p>
        <p id="recovered-draft">#{escape.(draft)}</p>
        <form action="/baseline/resume" method="post">
          <input name="_csrf_token" type="hidden" value="#{csrf}">
          <input name="key" aria-label="Operation ID" required>
          <input name="title" aria-label="Draft title" required>
          <button type="submit" name="phase" value="committed">Hold confirmed write</button>
          <button type="submit" name="phase" value="pending">Hold open transaction</button>
        </form>
      </main>
      <script>
        window.addEventListener('load', () => {
          requestAnimationFrame(() => fetch('/baseline/resume-viewed?marker=#{marker}&outcome='
            + encodeURIComponent(document.getElementById('resume-state').dataset.outcome)))
        });
      </script>
    </body></html>
    """)
  end

  def write(conn, %{"key" => key, "title" => title, "phase" => phase})
      when phase in ["committed", "pending"] and byte_size(key) in 1..72 and
             byte_size(title) in 1..120 do
    :persistent_term.put({__MODULE__, :write_requested}, true)

    if Regex.match?(~r/\Ams13-[a-z0-9-]+\z/, key) do
      :ok =
        MobileResumeStore.save(state_path(), @scope, 1, %{"title" => title}, @fields, Jason, key)

      write_before_interruption(key, phase)
      send_resp(conn, 409, "Fixture did not interrupt in time")
    else
      send_resp(conn, 422, "Invalid witness identifier")
    end
  end

  def write(conn, %{"phase" => "corrupt"}) do
    File.write!(state_path(), "deliberately not JSON")
    send_resp(conn, 204, "")
  end

  def write(conn, %{"phase" => "startup_unavailable"}) do
    File.mkdir_p!(Path.dirname(startup_flag()))
    File.write!(startup_flag(), "")
    send_resp(conn, 204, "")
  end

  def write(conn, %{"phase" => "startup_available"}) do
    _ = File.rm(startup_flag())
    send_resp(conn, 204, "")
  end

  def write(conn, _), do: send_resp(conn, 422, "Invalid fixture request")

  @doc false
  def startup_flag,
    do: Path.join([System.user_home!(), "ms13-fixture-state", "startup-unavailable"])

  def probe(conn, %{"key" => key}) when byte_size(key) in 1..72 do
    json(conn, %{
      write_requested: :persistent_term.get({__MODULE__, :write_requested}, false),
      held: :persistent_term.get({__MODULE__, :held}, nil),
      count: count_rows(key),
      viewed: :persistent_term.get({__MODULE__, :viewed}, nil)
    })
  end

  def viewed(conn, %{"marker" => marker, "outcome" => outcome}) do
    if marker == :persistent_term.get({__MODULE__, :last_marker}, nil) and
         outcome in ~w(safe_screen confirmed offer_explicit_retry check_again known_not_committed) do
      :persistent_term.put({__MODULE__, :viewed}, outcome)
    end

    send_resp(conn, 204, "")
  end

  defp write_before_interruption(key, "committed") do
    {:ok, _} = Repo.transaction(fn -> insert(key) end, timeout: 5_000)
    :persistent_term.put({__MODULE__, :held}, %{key: key, phase: "committed"})
    Process.sleep(45_000)
  end

  defp write_before_interruption(key, "pending") do
    Repo.transaction(
      fn ->
        insert(key)
        :persistent_term.put({__MODULE__, :held}, %{key: key, phase: "pending"})
        Process.sleep(45_000)
        Repo.rollback(:test_deadline)
      end,
      timeout: 50_000
    )
  end

  defp insert(key) do
    Repo.query!(
      "INSERT INTO ms13_writes (operation_id) VALUES (?) ON CONFLICT(operation_id) DO NOTHING",
      [key]
    )
  end

  defp count_rows(key) do
    %{rows: [[count]]} =
      Repo.query!("SELECT COUNT(*) FROM ms13_writes WHERE operation_id = ?", [key])

    count
  end

  defp state_path, do: Path.join([System.user_home!(), "ms13-fixture-state", "resume.json"])
  defp status(:confirmed), do: "Save confirmed"
  defp status(:offer_explicit_retry), do: "Not saved. Review before retrying."
  defp status(_), do: "No confirmed save"
end
