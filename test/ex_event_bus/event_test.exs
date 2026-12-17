defmodule ExEventBus.EventTest do
  @moduledoc """
  We use the TestEvents defined in the support directory to test the event bus.
  """

  use ExUnit.Case, async: true
  use ExEventBus.Event

  import ExEventBus.Redaction, only: [compile_spec!: 2]

  alias ExEventBus.TestEvents.{PlainListedEvent, RedactedEvent, RedactedListedEvent, TestEvent}

  defmodule TestStruct do
    defstruct [:aggregate, :changes, :initial_data, :metadata]
  end

  describe "build_event/4" do
    test "when event is not a module" do
      assert_raise ArgumentError, ":event is not a module defining an ExEventBus.Event", fn ->
        build_event(:event, %ExEventBus.TestEvents.TestEvent{}, %{}, %{}, %{})
      end
    end

    test "when event is not a module that defines a struct" do
      assert_raise ArgumentError,
                   "ExEventBus.Publisher is not a module defining an ExEventBus.Event",
                   fn ->
                     build_event(
                       ExEventBus.Publisher,
                       %ExEventBus.TestEvents.TestEvent{},
                       %{},
                       %{},
                       %{}
                     )
                   end
    end

    test "when event is not a module that defines an ExEventBus event" do
      assert_raise ArgumentError,
                   "ExEventBus.EventTest.TestStruct is not a module defining an ExEventBus.Event",
                   fn ->
                     build_event(TestStruct, %ExEventBus.TestEvents.TestEvent{}, %{}, %{}, %{})
                   end
    end

    test "build the ExEventBus event" do
      assert %ExEventBus.TestEvents.TestEvent{aggregate: %TestStruct{aggregate: %{foo: "bar"}}} =
               build_event(
                 ExEventBus.TestEvents.TestEvent,
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{},
                 %{},
                 %{}
               )
    end

    test "build the ExEventBus event with changes" do
      assert %ExEventBus.TestEvents.TestEvent{
               aggregate: %TestStruct{aggregate: %{foo: "bar"}},
               changes: %{foo: "bar"}
             } =
               build_event(
                 ExEventBus.TestEvents.TestEvent,
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{foo: "bar"},
                 %{},
                 %{}
               )
    end

    test "build the ExEventBus event with initial_data" do
      assert %ExEventBus.TestEvents.TestEvent{
               aggregate: %TestStruct{aggregate: %{foo: "bar"}},
               changes: %{foo: "bar"},
               initial_data: %{foo: "foo"}
             } =
               build_event(
                 ExEventBus.TestEvents.TestEvent,
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{foo: "bar"},
                 %{foo: "foo"},
                 %{}
               )
    end
  end

  describe "build_events/4" do
    test "when an empty list of events is provided" do
      assert [] =
               build_events(
                 [],
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{},
                 %{},
                 %{}
               )
    end

    test "when one event is provided in the list" do
      assert [%ExEventBus.TestEvents.TestEvent{aggregate: %TestStruct{aggregate: %{foo: "bar"}}}] =
               build_events(
                 [ExEventBus.TestEvents.TestEvent],
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{},
                 %{},
                 %{}
               )
    end

    test "when multiple events are provided in the list" do
      assert [
               %ExEventBus.TestEvents.TestEvent{aggregate: %TestStruct{aggregate: %{foo: "bar"}}},
               %ExEventBus.TestEvents.TestEvent1{aggregate: %TestStruct{aggregate: %{foo: "bar"}}}
             ] =
               build_events(
                 [ExEventBus.TestEvents.TestEvent, ExEventBus.TestEvents.TestEvent1],
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{},
                 %{},
                 %{}
               )
    end

    test "when one event is provided with initial_data" do
      assert [
               %ExEventBus.TestEvents.TestEvent{
                 aggregate: %TestStruct{aggregate: %{foo: "bar"}},
                 changes: %{foo: "bar"},
                 initial_data: %{foo: "baz"}
               }
             ] =
               build_events(
                 [ExEventBus.TestEvents.TestEvent],
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{foo: "bar"},
                 %{foo: "baz"},
                 %{}
               )
    end

    test "when multiple events are provided with initial_data" do
      assert [
               %ExEventBus.TestEvents.TestEvent{
                 aggregate: %TestStruct{aggregate: %{foo: "bar"}},
                 changes: %{foo: "bar"},
                 initial_data: %{foo: "baz"}
               },
               %ExEventBus.TestEvents.TestEvent1{
                 aggregate: %TestStruct{aggregate: %{foo: "bar"}},
                 changes: %{foo: "bar"},
                 initial_data: %{foo: "baz"}
               }
             ] =
               build_events(
                 [ExEventBus.TestEvents.TestEvent, ExEventBus.TestEvents.TestEvent1],
                 %TestStruct{aggregate: %{foo: "bar"}},
                 %{foo: "bar"},
                 %{foo: "baz"},
                 %{}
               )
    end
  end

  describe "defevent/2" do
    test "when given only a name, creates a module with that name" do
      assert %_{aggregate: nil, changes: nil, initial_data: nil, metadata: nil} =
               struct(ExEventBus.TestEvents.TestEvent)
    end

    test "when no redact option is given, redacts nothing" do
      assert TestEvent.__redact__() == %{}
    end

    test "when the redact option is given, stores the fields to redact, nested ones included" do
      assert RedactedEvent.__redact__() == %{
               "password" => :mask,
               "profile" => %{"ssn" => :mask},
               "posts" => %{"secret" => :mask, "author" => %{"email" => :mask}}
             }
    end

    test "when a field is listed both whole and nested, masks it whole" do
      assert compile_spec!(Event, redact: [:profile, profile: [:ssn]]) == %{"profile" => :mask}
      assert compile_spec!(Event, redact: [{:profile, [:ssn]}, :profile]) == %{"profile" => :mask}

      assert compile_spec!(Event, redact: [profile: [:ssn], profile: [ssn: [:last4]]]) ==
               %{"profile" => %{"ssn" => :mask}}

      assert compile_spec!(Event, redact: [profile: [ssn: [:last4]], profile: [:ssn]]) ==
               %{"profile" => %{"ssn" => :mask}}
    end

    test "when a field is listed nested twice, merges both" do
      assert compile_spec!(Event, redact: [profile: [:ssn], profile: [:bio]]) == %{
               "profile" => %{"ssn" => :mask, "bio" => :mask}
             }

      assert compile_spec!(Event,
               redact: [profile: [address: [:street]], profile: [address: [:zip]]]
             ) ==
               %{"profile" => %{"address" => %{"street" => :mask, "zip" => :mask}}}
    end

    test "when an option is unknown, raises at compile time" do
      assert_raise ArgumentError, ~r/unknown option :hide/, fn ->
        compile_event(hide: [:password])
      end
    end

    test "when the options are not a keyword list, raises at compile time" do
      assert_raise ArgumentError, ~r/must be a keyword list/, fn ->
        compile_event([:redact])
      end
    end

    test "when redact is not a list, raises at compile time" do
      assert_raise ArgumentError, ~r/redact must be a list/, fn ->
        compile_event(redact: :password)
      end
    end

    test "when an entry is invalid, raises at compile time" do
      for entry <- [
            nil,
            true,
            false,
            :__struct__,
            "password",
            1,
            {nil, [:name]},
            {true, [:name]},
            {false, [:name]},
            {:__struct__, [:name]},
            {:profile, []},
            {:profile, :ssn}
          ] do
        assert_raise ArgumentError, ~r/invalid redact entry/, fn ->
          compile_event(redact: [entry])
        end
      end
    end
  end

  describe "defevents/1" do
    test "when given names, creates one module per name" do
      assert %_{aggregate: nil, changes: nil, initial_data: nil, metadata: nil} =
               struct(ExEventBus.TestEvents.TestEvent1)

      assert %_{aggregate: nil, changes: nil, initial_data: nil, metadata: nil} =
               struct(ExEventBus.TestEvents.TestEvent2)
    end

    test "when an entry carries options, applies them to that event only" do
      assert PlainListedEvent.__redact__() == %{}
      assert RedactedListedEvent.__redact__() == %{"token" => :mask}
    end
  end

  describe "is_event" do
    test "returns true when the struct is an ExEventBus.Event" do
      struct = struct(ExEventBus.TestEvents.TestEvent, %{})
      assert is_event(struct)
    end

    test "returns false when the provided term is not an ExEventBus.Event" do
      refute is_event(%{})
    end
  end

  defp compile_event(opts) do
    container = Module.concat(__MODULE__, "Compiled#{System.unique_integer([:positive])}")

    Code.compile_string("""
    defmodule #{inspect(container)} do
      use ExEventBus.Event
      defevent(Event, #{inspect(opts)})
    end
    """)

    Module.concat(container, Event)
  end
end
