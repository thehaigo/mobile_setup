defmodule MobileSetupLinkMap do
  def run(paths) do
    if paths == [], do: raise("Pass Xcode application LinkMap paths, not .a files")
    IO.puts("map\tcomponent\tnamed_live_symbol_bytes")

    Enum.each(paths, fn path ->
      {_phase, _objects, sizes} =
        path
        |> File.stream!()
        |> Enum.reduce({:other, %{}, %{}}, &collect/2)

      if map_size(sizes) == 0, do: raise("No live symbol section in #{path}")

      sizes
      |> Enum.sort_by(fn {name, bytes} -> {-bytes, name} end)
      |> Enum.each(fn {name, bytes} ->
        IO.puts(Enum.join([Path.basename(path), name, bytes], "\t"))
      end)
    end)
  end

  defp collect("# Object files:" <> _, {_, objects, sizes}), do: {:objects, objects, sizes}
  defp collect("# Symbols:" <> _, {_, objects, sizes}), do: {:symbols, objects, sizes}
  defp collect("# Dead Stripped Symbols:" <> _, {_, objects, sizes}), do: {:other, objects, sizes}
  defp collect("# Sections:" <> _, {_, objects, sizes}), do: {:other, objects, sizes}
  defp collect("# " <> _, state), do: state

  defp collect(line, {:objects, objects, sizes}) do
    case Regex.run(~r/^\[\s*(\d+)\]\s+(.+)$/, String.trim_trailing(line)) do
      [_, id, source] -> {:objects, Map.put(objects, id, component(source)), sizes}
      _ -> {:objects, objects, sizes}
    end
  end

  defp collect(line, {:symbols, objects, sizes}) do
    case Regex.run(~r/^0x[0-9a-f]+\s+0x([0-9a-f]+)\s+\[\s*(\d+)\]/i, line) do
      [_, hex, id] ->
        name = Map.get(objects, id, "unattributed")
        size = String.to_integer(hex, 16)
        {:symbols, objects, Map.update(sizes, name, size, &(&1 + size))}

      _ ->
        {:symbols, objects, sizes}
    end
  end

  defp collect(_, state), do: state

  defp component(source) do
    case Regex.run(~r/(?:^|\/)([^\/()]+\.a)\([^)]+\)/, source) do
      [_, archive] -> archive
      _ -> "other-linked-symbols"
    end
  end
end

MobileSetupLinkMap.run(System.argv())
