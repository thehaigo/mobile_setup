defmodule MobileSetup.ResumeStore do
  @moduledoc false

  alias MobileSetup.ResumeContract

  # Bound reads before decoding. The mobile app passes its existing JSON codec;
  # MobileSetup does not introduce a production dependency.
  @max_bytes 96 * 1024

  @doc """
  Atomically replaces a private resume file after a successful write and sync.

  The app chooses a path in its persistent sandbox, outside the unpacked release.
  The codec must provide the same encode/1 and decode/1 contract as Jason.
  """
  def save(path, scope, version, draft, allowed_fields, codec, pending_key \\ nil) do
    with {:ok, snapshot} <-
           ResumeContract.snapshot(scope, version, draft, allowed_fields, pending_key),
         {:ok, encoded} when is_binary(encoded) and byte_size(encoded) <= @max_bytes <-
           codec.encode(snapshot),
         :ok <- File.mkdir_p(Path.dirname(path)) do
      atomic_replace(path, encoded)
    else
      {:ok, _} -> {:error, :snapshot_too_large}
      {:error, _} = error -> error
    end
  end

  def load(path, scope, version, allowed_fields, codec) do
    with {:ok, stat} <- File.lstat(path),
         :regular <- stat.type,
         {:ok, encoded} <- read_bounded(path),
         true <- is_binary(encoded) and byte_size(encoded) <= @max_bytes,
         {:ok, state} <- codec.decode(encoded) do
      ResumeContract.restore(state, scope, version, allowed_fields)
    else
      _ -> :safe_screen
    end
  end

  defp read_bounded(path) do
    File.open(path, [:read, :binary], fn device -> IO.binread(device, @max_bytes + 1) end)
  end

  defp atomic_replace(path, encoded) do
    suffix = 16 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)
    temporary = path <> ".tmp-" <> suffix

    case File.open(temporary, [:write, :binary, :exclusive]) do
      {:ok, device} ->
        try do
          written =
            with :ok <- File.chmod(temporary, 0o600),
                 :ok <- IO.binwrite(device, encoded) do
              :file.sync(device)
            end

          closed = File.close(device)

          with :ok <- written, :ok <- closed do
            File.rename(temporary, path)
          end
        after
          File.rm(temporary)
        end

      {:error, _} = error ->
        error
    end
  end
end
