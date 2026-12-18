defmodule MobileSetupFootprint do
  @header "archive\tlayer\tcomponent\tfiles\tcompressed_bytes\texpanded_file_bytes"

  def run(paths) do
    if paths == [], do: raise("Pass one or more .apk, .aab or .ipa/.app ZIP artifacts")

    IO.puts(@header)

    Enum.each(paths, fn path ->
      basename = Path.basename(path)
      zip_path = String.to_charlist(path)
      entries = entries(zip_path)
      byte_size = File.stat!(path).size
      payload = Enum.sum(Enum.map(entries, &elem(&1, 2)))

      report(basename, "outer", "archive-file", 1, byte_size, 0)
      report(basename, "outer", "archive-overhead", 0, byte_size - payload, 0)
      group(basename, "outer-payload", entries, &outer/1)

      for {name, _, _} <- entries, Path.basename(name) == "app.zip" do
        name_chars = String.to_charlist(name)

        {:ok, [{^name_chars, binary}]} =
          :zip.extract(zip_path, [:memory, {:file_list, [name_chars]}])

        group(basename, "inside-app.zip", entries(binary), &app_release/1)
      end
    end)
  end

  defp entries(source) do
    {:ok, rows} = :zip.table(source)

    for {:zip_file, name, {:file_info, size, :regular, _, _, _, _, _, _, _, _, _, _, _}, _,
         _offset, compressed} <- rows do
      {List.to_string(name), size, compressed}
    end
  end

  defp outer(name) do
    case Regex.run(~r{(?:^|/)lib/([^/]+)/([^/]+\.so)$}, name) do
      [_, abi, "liberlang.so"] -> "native-beam/#{abi}"
      [_, abi, "lib__" <> _] -> "beam-executable/#{abi}"
      [_, abi, _] -> "other-native/#{abi}"
      _ -> non_native(name)
    end
  end

  defp non_native(name) do
    base = Path.basename(name)

    cond do
      base == "app.zip" ->
        "release-app.zip"

      String.starts_with?(base, "desktop-runtime-") ->
        "runtime-assets/#{Path.rootname(base)}"

      String.starts_with?(base, "desktop-nif-") ->
        "nif-assets/#{Path.rootname(base)}"

      String.ends_with?(Path.dirname(name), ".app") and
          Path.basename(Path.dirname(name), ".app") == base ->
        "ios-executable"

      true ->
        "other-packaged"
    end
  end

  defp app_release(name) do
    case Regex.run(~r{\Alib/([^/]+)/(ebin|priv)/}, name) do
      [_, app, type] -> "#{type}/#{app}"
      _ -> "other-release-files"
    end
  end

  defp group(archive, layer, entries, categorize) do
    entries
    |> Enum.group_by(fn {name, _, _} -> categorize.(name) end)
    |> Enum.sort_by(fn {name, group} -> {-Enum.sum(Enum.map(group, &elem(&1, 2))), name} end)
    |> Enum.each(fn {name, group} ->
      report(
        archive,
        layer,
        name,
        length(group),
        Enum.sum(Enum.map(group, &elem(&1, 2))),
        Enum.sum(Enum.map(group, &elem(&1, 1)))
      )
    end)
  end

  defp report(archive, layer, part, files, packed, raw) do
    IO.puts(Enum.join([archive, layer, part, files, packed, raw], "\t"))
  end
end

MobileSetupFootprint.run(System.argv())
