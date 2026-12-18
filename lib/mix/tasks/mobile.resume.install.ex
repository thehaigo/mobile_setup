defmodule Mix.Tasks.Mobile.Resume.Install do
  use Mix.Task

  @shortdoc "Add the optional mobile draft and write recovery modules"

  @moduledoc """
  Copies the versioned resume helpers into a Phoenix project. The helpers are
  opt-in, run in the application, and do not make MobileSetup a production
  dependency. The application supplies its approved fields, verified account
  and session scope, private storage path, and authoritative write lookup.
  """

  @contract Path.expand("../../mobile_setup/resume_contract.ex", __DIR__)
  @store Path.expand("../../mobile_setup/resume_store.ex", __DIR__)
  @external_resource @contract
  @external_resource @store
  @sources [
    {"mobile_resume_contract.ex", File.read!(@contract)},
    {"mobile_resume_store.ex", File.read!(@store)}
  ]

  @impl true
  def run(args) do
    {options, positional, invalid} = OptionParser.parse(args, strict: [namespace: :string])
    if positional != [] or invalid != [], do: Mix.raise("Usage: mix mobile.resume.install")

    %{app_name: app_name, app_namespace: namespace, current_path: root} =
      MobileSetup.Util.get_host_project_config(options)

    install!(root, app_name, namespace)
  end

  @doc false
  def install!(root, app_name, namespace) do
    unless app_name =~ ~r/\A[a-z][a-z0-9_]*\z/ and namespace =~ ~r/\A[A-Z]\w*(\.[A-Z]\w*)*\z/ do
      Mix.raise("Invalid application namespace or name")
    end

    destination = Path.join([root, "lib", app_name])

    files =
      Enum.map(@sources, fn {filename, source} ->
        source =
          source
          |> String.replace("MobileSetup.ResumeContract", namespace <> ".MobileResumeContract")
          |> String.replace("MobileSetup.ResumeStore", namespace <> ".MobileResumeStore")
          |> String.replace(
            "alias #{namespace}.MobileResumeContract",
            "alias #{namespace}.MobileResumeContract, as: ResumeContract"
          )

        {Path.join(destination, filename), source}
      end)

    # Refuse a conflict before writing either module. Identical generated files
    # may be retained on rerun.
    pending =
      Enum.filter(files, fn {path, wanted} ->
        case File.read(path) do
          {:ok, ^wanted} -> false
          {:error, :enoent} -> true
          _ -> Mix.raise("Existing file left unchanged: #{Path.basename(path)}")
        end
      end)

    File.mkdir_p!(destination)

    Enum.each(pending, fn {path, source} ->
      File.write!(path, source, [:exclusive])
    end)

    :ok
  end
end
