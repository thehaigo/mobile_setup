defmodule MobileSetup.ResumeContract do
  @moduledoc false

  @max_id_bytes 128
  @max_field_bytes 4_096
  @max_fields 16

  @doc """
  Builds the small, JSON-compatible state an app may save outside its release files.

  Scope IDs are app-assigned opaque identifiers, not credentials. Only their
  combined digest is stored. Only the named
  text fields are serialized; arbitrary params and nested terms are never copied.
  """
  def snapshot(scope, version, draft, allowed_fields, pending_key \\ nil)

  def snapshot(scope, version, draft, allowed_fields, pending_key)
      when is_integer(version) and version > 0 and is_map(draft) and is_list(allowed_fields) do
    with {:ok, binding} <- scope_digest(scope),
         {:ok, projected} <- project(draft, allowed_fields),
         true <- is_nil(pending_key) or identifier?(pending_key) do
      state = %{"binding" => binding, "version" => version, "draft" => projected}
      {:ok, if(is_nil(pending_key), do: state, else: Map.put(state, "pending_key", pending_key))}
    else
      false -> {:error, :invalid_pending_key}
      {:error, _} = error -> error
    end
  end

  def snapshot(_, _, _, _, _), do: {:error, :invalid_resume_state}

  @doc """
  Unrecognized versions, malformed content, and different accounts or sessions
  all go to the app's safe screen. The caller must know the current identity.
  """
  def restore(state, scope, version, allowed_fields) do
    with %{"binding" => saved, "version" => ^version, "draft" => draft} <- state,
         {:ok, current} <- scope_digest(scope),
         true <- saved == current,
         pending_key = state["pending_key"],
         {:ok, validated} <- snapshot(scope, version, draft, allowed_fields, pending_key),
         ^state <- validated do
      {:ok, %{draft: draft, pending_key: pending_key}}
    else
      _ -> :safe_screen
    end
  end

  @doc """
  Interprets a status lookup made against the authoritative store.

  This function never sends a write. A not-committed result permits an explicit
  retry only if the backend honors the same idempotency key. An unknown result
  must not appear as success.
  """
  def write_outcome(receipt, expected_key, idempotent?)
      when is_binary(expected_key) and byte_size(expected_key) in 1..@max_id_bytes do
    case receipt do
      {:committed, ^expected_key} -> :confirmed
      {:not_committed, ^expected_key} when idempotent? == true -> :offer_explicit_retry
      {:not_committed, ^expected_key} -> :known_not_committed
      _ -> :check_again
    end
  end

  def write_outcome(_, _, _), do: :check_again

  defp scope_digest(%{account_id: account, session_id: session}) do
    with true <- identifier?(account), true <- identifier?(session) do
      framed = [<<byte_size(account)::16>>, account, <<byte_size(session)::16>>, session]
      {:ok, Base.encode16(:crypto.hash(:sha256, framed), case: :lower)}
    else
      _ -> {:error, :invalid_scope}
    end
  end

  defp scope_digest(_), do: {:error, :invalid_scope}

  defp identifier?(id) when is_binary(id),
    do: byte_size(id) in 1..@max_id_bytes and String.valid?(id)

  defp identifier?(_), do: false

  defp project(draft, allowed_fields) when length(allowed_fields) <= @max_fields do
    if Enum.all?(allowed_fields, &identifier?/1) do
      picked = Map.take(draft, allowed_fields)

      if Enum.all?(picked, fn {_key, value} ->
           is_binary(value) and byte_size(value) <= @max_field_bytes and String.valid?(value)
         end) do
        {:ok, picked}
      else
        {:error, :invalid_draft}
      end
    else
      {:error, :invalid_allowlist}
    end
  end

  defp project(_, _), do: {:error, :invalid_allowlist}
end
