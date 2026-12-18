defmodule MsBaselineWeb.RecoveryLive do
  use MsBaselineWeb, :live_view

  def mount(_params, _session, socket) do
    mount_id = System.unique_integer([:positive, :monotonic])

    if connected?(socket) do
      pid = transport_pid(socket)

      Agent.update(__MODULE__, fn state ->
        transports =
          state.transports |> Enum.filter(&Process.alive?/1) |> MapSet.new() |> MapSet.put(pid)

        %{
          state
          | transports: transports,
            max_active: max(state.max_active, MapSet.size(transports))
        }
      end)
    end

    {:ok, assign(socket, mount_id: mount_id, ack: 0, armed: false, pending_ack: nil)}
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <h1>MobileSetup recovery fixture</h1>
      <p id="page-identity" phx-hook="RecoveryDocument" phx-update="ignore">document pending</p>
      <p id="mount-id">Mount: {@mount_id}</p>
      <p id="operation-ack">Ack: {@ack}</p>
      <button id="probe-operation" type="button" phx-click="probe" class="btn">Probe operation</button>
      <button id="drop-transport" type="button" phx-click="drop" class="btn" disabled={@armed}>
        Drop socket in 2s
      </button>
      <p :if={@armed} id="drop-armed">Transport drop armed</p>
    </Layouts.app>
    """
  end

  # Only the disposable baseline application exposes this control.
  def child_spec(opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}}

  def start_link(_opts) do
    Agent.start_link(
      fn -> %{command: nil, report: nil, transports: MapSet.new(), max_active: 0} end,
      name: __MODULE__
    )
  end

  def control_state do
    Agent.get(__MODULE__, fn state ->
      %{
        command: state.command,
        report: state.report,
        max_active: state.max_active,
        active: Enum.count(state.transports, &Process.alive?/1)
      }
    end)
  end

  def set_control(command), do: Agent.update(__MODULE__, &%{&1 | command: command, report: nil})

  def handle_event("recovery_command", %{"id" => id, "doc" => doc}, socket)
      when byte_size(id) in 1..80 and byte_size(doc) in 1..80 do
    case control_state().command do
      %{"id" => ^id, "action" => action} when action in ["probe", "drop"] ->
        {:noreply, socket} = handle_event(action, %{}, socket)

        report = %{
          id: id,
          doc: doc,
          mount: socket.assigns.mount_id,
          action: action,
          ack: socket.assigns.ack
        }

        {:reply, %{id: id}, assign(socket, :pending_ack, report)}

      _ ->
        {:reply, %{ignored: true}, socket}
    end
  end

  def handle_event("recovery_reply_seen", %{"id" => id}, socket) do
    if match?(%{id: ^id}, socket.assigns.pending_ack) do
      report = socket.assigns.pending_ack

      Agent.update(__MODULE__, fn
        %{command: %{"id" => ^id}} = state -> %{state | report: report}
        state -> state
      end)
    end

    {:noreply, assign(socket, :pending_ack, nil)}
  end

  def handle_event("probe", _params, socket) do
    {:noreply, update(socket, :ack, &(&1 + 1))}
  end

  def handle_event("drop", _params, %{assigns: %{armed: true}} = socket), do: {:noreply, socket}

  def handle_event("drop", _params, socket) do
    transport = transport_pid(socket)
    Process.send_after(self(), {:drop_transport, transport}, 2_000)
    {:noreply, assign(socket, :armed, true)}
  end

  def handle_info({:drop_transport, transport}, socket) do
    Process.exit(transport, :kill)
    {:noreply, socket}
  end
end
