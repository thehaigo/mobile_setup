defmodule MobileSetup.ResumeInstallTest do
  use ExUnit.Case, async: true

  alias Mix.Tasks.Mobile.Resume.Install

  setup do
    root = MobileSetup.Test.TempDir.create!("ms13-install")
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  test "install emits application-owned modules and is safe to rerun", %{root: root} do
    assert :ok = Install.install!(root, "sample", "Sample")
    assert :ok = Install.install!(root, "sample", "Sample")
    contract = File.read!(Path.join(root, "lib/sample/mobile_resume_contract.ex"))
    store = File.read!(Path.join(root, "lib/sample/mobile_resume_store.ex"))
    assert contract =~ "defmodule Sample.MobileResumeContract"
    assert store =~ "defmodule Sample.MobileResumeStore"
    assert store =~ "alias Sample.MobileResumeContract, as: ResumeContract"
    refute contract =~ "MobileSetup."
    refute store =~ "MobileSetup."
  end

  test "an existing customized module prevents installation without modifying it", %{root: root} do
    folder = Path.join(root, "lib/sample")
    File.mkdir_p!(folder)
    existing = Path.join(folder, "mobile_resume_store.ex")
    File.write!(existing, "# application-owned\n")

    assert_raise Mix.Error, ~r/Existing file left unchanged/, fn ->
      Install.install!(root, "sample", "Sample")
    end

    assert File.read!(existing) == "# application-owned\n"
    refute File.exists?(Path.join(folder, "mobile_resume_contract.ex"))
  end
end
