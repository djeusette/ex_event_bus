defmodule ExEventBus.WorkerTest do
  use ExUnit.Case, async: false
  use ExEventBus.Event
  use Oban.Testing, repo: ExEventBus.TestEventBus.repo()

  alias Ecto.Adapters.SQL.Sandbox
  alias ExEventBus.TestEvents
  alias ExEventBus.Worker

  setup tags do
    pid = Sandbox.start_owner!(ExEventBus.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
  end

  describe "perform/1" do
    test "executes the event handler for the given event" do
      event =
        struct(TestEvents.TestEvent, %{
          aggregate: %{name: "John"},
          changes: %{name: "John"}
        })
        |> JSON.encode!()
        |> JSON.decode!()

      assert {:ok, %TestEvents.TestEvent{} = returned_event} =
               Worker.perform(%Oban.Job{
                 inserted_at: DateTime.utc_now(),
                 attempt: 2,
                 args: %{
                   "event" => "Elixir.ExEventBus.TestEvents.TestEvent",
                   "aggregate" => Map.get(event, "aggregate"),
                   "changes" => Map.get(event, "changes"),
                   "metadata" => Map.get(event, "metadata"),
                   "event_handler" => "Elixir.ExEventBus.TestEventHandler"
                 }
               })

      assert is_event(returned_event)

      assert %{"inserted_at" => _, "attempt" => 2, "max_attempts" => 20} = returned_event.metadata
    end

    test "passes the job's initial_data to the event handler" do
      assert {:ok, %TestEvents.TestEvent{} = returned_event} =
               Worker.perform(%Oban.Job{
                 inserted_at: DateTime.utc_now(),
                 attempt: 1,
                 args: %{
                   "event" => "Elixir.ExEventBus.TestEvents.TestEvent",
                   "aggregate" => %{"name" => "Jane"},
                   "changes" => %{"name" => "Jane"},
                   "initial_data" => %{"name" => "John"},
                   "metadata" => %{},
                   "event_handler" => "Elixir.ExEventBus.TestEventHandler"
                 }
               })

      assert returned_event.initial_data == %{"name" => "John"}
    end

    test "builds the event with nil initial_data when the job args lack it" do
      assert {:ok, %TestEvents.TestEvent{} = returned_event} =
               Worker.perform(%Oban.Job{
                 inserted_at: DateTime.utc_now(),
                 attempt: 1,
                 args: %{
                   "event" => "Elixir.ExEventBus.TestEvents.TestEvent",
                   "aggregate" => %{"name" => "Jane"},
                   "changes" => %{"name" => "Jane"},
                   "metadata" => %{},
                   "event_handler" => "Elixir.ExEventBus.TestEventHandler"
                 }
               })

      assert returned_event.initial_data == nil
      assert returned_event.changes == %{"name" => "Jane"}
    end
  end
end
