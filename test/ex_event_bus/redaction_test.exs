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
      event = %TestEvent{aggregate: %{password: "secret"}, changes: %{password: "secret"}}

      assert redact(event) == event
    end

    test "when the event module does not define a redact spec, returns it unchanged" do
      event = %HandWrittenEvent{changes: %{password: "secret"}}

      assert redact(event) == event
    end

    test "masks a declared field in aggregate, changes and initial_data" do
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

    test "masks string keys" do
      event = %RedactedEvent{changes: %{"password" => "new", "profile" => %{"ssn" => "123"}}}

      assert redact(event).changes == %{
               "password" => "**redacted**",
               "profile" => %{"ssn" => "**redacted**"}
             }
    end

    test "keeps nil and adds no missing key" do
      event = %RedactedEvent{changes: %{password: nil}, initial_data: %{name: "John"}}

      assert %RedactedEvent{changes: %{password: nil}, initial_data: %{name: "John"}} =
               redact(event)
    end

    test "when aggregate, changes or initial_data is nil, keeps it nil" do
      event = %RedactedEvent{}

      assert redact(event) == event
    end

    test "masks a nested field in a map or a struct" do
      event = %RedactedEvent{
        aggregate: %Account{profile: %Account{name: "profile", password: "kept"}},
        changes: %{profile: %{ssn: "123", bio: "Engineer"}}
      }

      redacted = redact(event)

      assert redacted.changes == %{profile: %{ssn: "**redacted**", bio: "Engineer"}}
      assert redacted.aggregate.profile == %Account{name: "profile", password: "kept"}
    end

    test "masks a nested field in each item of a list, at every level" do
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

    test "keeps an empty list" do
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

    test "leaves an association that is not loaded as is" do
      not_loaded = %Ecto.Association.NotLoaded{
        __field__: :profile,
        __owner__: Account,
        __cardinality__: :one
      }

      event = %RedactedEvent{aggregate: %Account{profile: not_loaded}}

      assert redact(event).aggregate.profile == not_loaded
    end

    test "leaves metadata as is" do
      event = %RedactedEvent{metadata: %{"password" => "secret"}}

      assert redact(event).metadata == %{"password" => "secret"}
    end

    test "redacting twice gives the same event" do
      event = %RedactedEvent{
        aggregate: %Account{password: "new"},
        changes: %{password: "new", posts: [%{secret: "a"}]}
      }

      assert event |> redact() |> redact() == redact(event)
    end
  end
end
