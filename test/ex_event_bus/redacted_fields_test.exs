defmodule ExEventBus.RedactedFieldsTest do
  use ExUnit.Case, async: true

  import Ecto.Changeset, only: [cast: 3, change: 2]
  import ExEventBus.EctoRepoWrapper, only: [get_changes: 1, get_initial_data: 1]

  alias ExEventBus.Schemas.{Credential, Profile, User}

  describe "get_changes/1" do
    test "when a field is marked redact, masks its value" do
      changeset = change(%Credential{}, label: "new", secret: "typed")

      assert get_changes(changeset) == %{label: "new", secret: "**redacted**"}
    end

    test "when a marked field is cleared, keeps nil" do
      changeset = change(%Credential{secret: "stored"}, secret: nil)

      assert get_changes(changeset) == %{secret: nil}
    end

    test "when a marked field is virtual, masks its value" do
      changeset = change(%Credential{}, typed_secret: "typed")

      assert get_changes(changeset) == %{typed_secret: "**redacted**"}
    end

    test "when a marked field holds a map, masks the whole map" do
      changeset = change(%Credential{}, details: %{"pin" => "1234"})

      assert get_changes(changeset) == %{details: "**redacted**"}
    end

    test "when a nested changeset has a marked field, masks it" do
      changeset = change(%Credential{}, child: %{label: "child", secret: "typed"})

      assert get_changes(changeset) == %{child: %{label: "child", secret: "**redacted**"}}
    end

    test "when a list of nested changesets has marked fields, masks each of them" do
      changeset = change(%Credential{}, children: [%{secret: "first"}, %{secret: "second"}])

      assert get_changes(changeset) == %{
               children: [%{secret: "**redacted**"}, %{secret: "**redacted**"}]
             }
    end

    test "when a map holds a record, masks its marked fields" do
      changeset = change(%Credential{}, extra: %{"owner" => %Credential{secret: "typed"}})

      assert get_changes(changeset) == %{
               extra: %{"owner" => %Credential{secret: "**redacted**"}}
             }
    end

    test "when the schema module is not loaded yet, masks its marked fields" do
      changeset = change(%Credential{}, secret: "typed")
      :code.purge(Credential)
      :code.delete(Credential)

      assert get_changes(changeset) == %{secret: "**redacted**"}
    end

    test "when the changeset has no schema, copies the values" do
      changeset = cast({%{}, %{secret: :string}}, %{secret: "typed"}, [:secret])

      assert get_changes(changeset) == %{secret: "typed"}
    end
  end

  describe "get_initial_data/1" do
    test "when a field is marked redact, masks its previous value" do
      changeset = change(%Credential{label: "old", secret: "stored"}, label: "new", secret: nil)

      assert get_initial_data(changeset) == %{label: "old", secret: "**redacted**"}
    end

    test "when a marked field was empty, keeps nil" do
      changeset = change(%Credential{}, secret: "typed")

      assert get_initial_data(changeset) == %{secret: nil}
    end

    test "when a nested changeset has a marked field, masks its previous value" do
      child = %Credential{id: "child-id", label: "old", secret: "stored"}
      changeset = change(%Credential{child: child}, child: change(child, secret: "typed"))

      assert get_initial_data(changeset) == %{child: %{secret: "**redacted**"}}
    end

    test "when a list of nested changesets has marked fields, masks their previous values" do
      child = %Credential{id: "child-id", secret: "stored"}
      changeset = change(%Credential{children: [child]}, children: [change(child, secret: nil)])

      assert get_initial_data(changeset) == %{children: [%{secret: "**redacted**"}]}
    end

    test "when an embed with a marked field is removed, masks it in the previous record" do
      child = %Credential{label: "child", secret: "stored"}
      changeset = change(%Credential{child: child}, child: nil)

      assert get_initial_data(changeset) == %{child: %{child | secret: "**redacted**"}}
    end

    test "when a removed embed holds others, masks their marked fields too" do
      child = %Credential{
        child: %Credential{secret: "first"},
        children: [%Credential{secret: "second"}]
      }

      changeset = change(%Credential{child: child}, child: nil)

      assert get_initial_data(changeset) == %{
               child: %Credential{
                 child: %Credential{secret: "**redacted**"},
                 children: [%Credential{secret: "**redacted**"}]
               }
             }
    end

    test "when a nested changeset removes an embed, masks it in the previous record" do
      grandchild = %Credential{label: "grandchild", secret: "stored"}
      child = %Credential{id: "child-id", child: grandchild}
      changeset = change(%Credential{child: child}, child: change(child, child: nil))

      assert get_initial_data(changeset) == %{
               child: %{child: %{grandchild | secret: "**redacted**"}}
             }
    end

    test "when a list of embeds is emptied, holds none of their values" do
      children = [%Credential{id: "child-id", secret: "stored"}]
      changeset = change(%Credential{children: children}, children: [])

      assert get_initial_data(changeset) == %{children: [%{}]}
    end

    test "when a previous record has an association that is not loaded, copies it as is" do
      profile = %Profile{id: 1, bio: "Engineer"}
      changeset = %Ecto.Changeset{data: %User{profile: profile}, changes: %{profile: nil}}

      assert get_initial_data(changeset) == %{profile: profile}
    end

    test "when a removed embed holds a record in a plain field, masks its marked fields" do
      child = %Credential{extra: %Credential{secret: "stored"}}
      changeset = change(%Credential{child: child}, child: nil)

      assert get_initial_data(changeset) == %{
               child: %Credential{extra: %Credential{secret: "**redacted**"}}
             }
    end

    test "when a previous record has a loaded association, masks its marked fields" do
      profile = %Profile{id: 1, user: %User{name: "Ada", password: "typed"}}
      changeset = %Ecto.Changeset{data: %User{profile: profile}, changes: %{profile: nil}}

      assert get_initial_data(changeset) == %{
               profile: %Profile{id: 1, user: %User{name: "Ada", password: "**redacted**"}}
             }
    end

    test "when the changeset has no schema, copies the previous values" do
      changeset = cast({%{secret: "stored"}, %{secret: :string}}, %{secret: "typed"}, [:secret])

      assert get_initial_data(changeset) == %{secret: "stored"}
    end
  end
end
