defmodule ExEventBus.RedactionTest do
  use ExUnit.Case, async: true

  import ExEventBus.Redaction, only: [redact: 1]

  alias ExEventBus.TestEvents.{RedactedEvent, TestEvent}

  defmodule Account do
    defstruct [:name, :password, :profile, :posts]
  end

  defmodule HandWrittenEvent do
    defstruct [:aggregate, :changes, :initial_data, :metadata, __event_bus_event__: true]
  end

  describe "redact/1" do
    test "when the event declares no field, returns it unchanged" do
      event = %TestEvent{aggregate: ["plain value"], changes: %{password: "secret"}}

      assert redact(event) == event
    end

    test "when the event module does not define a redact spec, returns it unchanged" do
      event = %HandWrittenEvent{changes: %{password: "secret"}}

      assert redact(event) == event
    end

    test "when a field is declared, masks it in aggregate, changes and initial_data" do
      event = %RedactedEvent{
        aggregate: %Account{name: "John", password: "new"},
        changes: %{password: "new"},
        initial_data: %{password: "old"}
      }

      assert %RedactedEvent{
               aggregate: %Account{name: "John", password: "**redacted**"},
               changes: %{password: "**redacted**"},
               initial_data: %{password: "**redacted**"}
             } = redact(event)
    end

    test "when keys are strings, masks them" do
      event = %RedactedEvent{changes: %{"password" => "new", "profile" => %{"ssn" => "123"}}}

      assert redact(event).changes == %{
               "password" => "**redacted**",
               "profile" => %{"ssn" => "**redacted**"}
             }
    end

    test "when a declared field is nil or missing, keeps it nil and adds no key" do
      event = %RedactedEvent{changes: %{password: nil}, initial_data: %{name: "John"}}

      assert %RedactedEvent{changes: %{password: nil}, initial_data: %{name: "John"}} =
               redact(event)
    end

    test "when aggregate, changes or initial_data is nil, keeps it nil" do
      event = %RedactedEvent{}

      assert redact(event) == event
    end

    test "when a field is declared nested, masks it in a map and leaves a struct without it alone" do
      event = %RedactedEvent{
        aggregate: %Account{profile: %Account{name: "profile", password: "kept"}},
        changes: %{profile: %{ssn: "123", bio: "Engineer"}}
      }

      redacted = redact(event)

      assert redacted.changes == %{profile: %{ssn: "**redacted**", bio: "Engineer"}}
      assert redacted.aggregate.profile == %Account{name: "profile", password: "kept"}
    end

    test "when a nested field sits in a list, masks it in each item, at every level" do
      event = %RedactedEvent{
        changes: %{
          posts: [
            %{title: "first", secret: "a", author: %{email: "a@example.com", name: "A"}},
            %{title: "second", secret: "b"}
          ]
        }
      }

      assert redact(event).changes == %{
               posts: [
                 %{
                   title: "first",
                   secret: "**redacted**",
                   author: %{email: "**redacted**", name: "A"}
                 },
                 %{title: "second", secret: "**redacted**"}
               ]
             }
    end

    test "when a nested list is empty, keeps it empty" do
      event = %RedactedEvent{changes: %{posts: []}}

      assert redact(event).changes == %{posts: []}
    end

    test "when a whole field holds a map or a list, masks all of it" do
      event = %RedactedEvent{
        changes: %{password: %{"hash" => "abc"}},
        initial_data: %{password: ["abc"]}
      }

      assert %RedactedEvent{
               changes: %{password: "**redacted**"},
               initial_data: %{password: "**redacted**"}
             } = redact(event)
    end

    test "when a nested path meets a plain value, masks it" do
      event = %RedactedEvent{changes: %{profile: "123-45-6789"}}

      assert redact(event).changes == %{profile: "**redacted**"}
    end

    test "when a nested path meets a list of plain values, masks each item" do
      event = %RedactedEvent{changes: %{profile: ["123-45-6789", nil, "987-65-4321"]}}

      assert redact(event).changes == %{profile: ["**redacted**", nil, "**redacted**"]}
    end

    test "when a nested map has keys that are neither atoms nor strings, leaves them as is" do
      event = %RedactedEvent{changes: %{profile: %{1 => "kept", {:a, :b} => "kept", ssn: "123"}}}

      assert redact(event).changes == %{
               profile: %{1 => "kept", {:a, :b} => "kept", ssn: "**redacted**"}
             }
    end

    test "when an association is not loaded, leaves it as is" do
      not_loaded = %Ecto.Association.NotLoaded{
        __field__: :profile,
        __owner__: Account,
        __cardinality__: :one
      }

      event = %RedactedEvent{aggregate: %Account{profile: not_loaded}}

      assert redact(event).aggregate.profile == not_loaded
    end

    test "when metadata holds a declared field name, leaves it as is" do
      event = %RedactedEvent{metadata: %{"password" => "secret"}}

      assert redact(event).metadata == %{"password" => "secret"}
    end

    test "when redacted twice, gives the same event" do
      event = %RedactedEvent{
        aggregate: %Account{password: "new"},
        changes: %{password: "new", posts: [%{secret: "a"}]}
      }

      assert event |> redact() |> redact() == redact(event)
    end
  end
end
