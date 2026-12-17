defmodule ExEventBus.RedactionIntegrationTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: ExEventBus.Repo

  alias Ecto.Adapters.SQL.Sandbox
  alias ExEventBus.IntegrationTestEventHandler
  alias ExEventBus.IntegrationTestEvents.UserUpdatedRedacted
  alias ExEventBus.Repo
  alias ExEventBus.Schemas.User
  alias ExEventBus.TestEventBus
  alias ExEventBus.Worker

  setup do
    :ok = Sandbox.checkout(Repo)

    TestEventBus.clear_subscribers()
    {:ok, _bus} = start_supervised({TestEventBus, []})
    {:ok, _handler} = start_supervised({IntegrationTestEventHandler, [event_bus: TestEventBus]})

    :ok
  end

  defp insert_user!(attrs) do
    %User{}
    |> User.changeset(attrs)
    |> Repo.insert!()
  end

  defp stored_args do
    assert [%Oban.Job{args: args}] = all_enqueued(worker: Worker)
    args
  end

  describe "Repo.update/2" do
    test "when the success event declares fields, stores them masked in changes, initial_data and aggregate" do
      user = insert_user!(%{name: "John", email: "old@example.com"})

      assert {:ok, %User{email: "secret@example.com"}} =
               user
               |> User.changeset(%{name: "Jane", email: "secret@example.com"})
               |> Repo.update(success_event: UserUpdatedRedacted)

      args = stored_args()

      refute inspect(args) =~ "secret@example.com"
      refute inspect(args) =~ "old@example.com"

      assert %{
               "changes" => %{"name" => "Jane", "email" => "**redacted**"},
               "initial_data" => %{"name" => "John", "email" => "**redacted**"},
               "aggregate" => %{"name" => "Jane", "email" => "**redacted**"}
             } = args
    end

    test "when a declared field is the only change, still publishes the event" do
      user = insert_user!(%{name: "John", email: "old@example.com"})

      assert {:ok, %User{}} =
               user
               |> User.changeset(%{email: "secret@example.com"})
               |> Repo.update(success_event: UserUpdatedRedacted)

      args = stored_args()

      refute inspect(args) =~ "secret@example.com"
      assert %{"changes" => %{"email" => "**redacted**"}} = args
    end

    test "when a declared field is nested in associations, stores it masked" do
      user =
        insert_user!(%{
          name: "John",
          email: "old@example.com",
          profile: %{bio: "old bio"},
          posts: [%{title: "old title"}]
        })

      [post] = user.posts

      assert {:ok, %User{}} =
               user
               |> User.changeset(%{
                 profile: %{id: user.profile.id, bio: "new bio"},
                 posts: [%{id: post.id, title: "new title", body: "kept"}]
               })
               |> Repo.update(success_event: UserUpdatedRedacted)

      args = stored_args()

      for value <- ["old bio", "new bio", "old title", "new title"] do
        refute inspect(args) =~ value
      end

      assert %{
               "changes" => %{
                 "profile" => %{"bio" => "**redacted**"},
                 "posts" => [%{"title" => "**redacted**", "body" => "kept"}]
               },
               "initial_data" => %{
                 "profile" => %{"bio" => "**redacted**"},
                 "posts" => [%{"title" => "**redacted**"}]
               }
             } = args
    end
  end

  describe "publish/1" do
    test "when the event declares fields, stores them masked" do
      TestEventBus.publish(%UserUpdatedRedacted{
        aggregate: %{"email" => "secret@example.com"},
        changes: %{email: "secret@example.com"},
        initial_data: %{email: "old@example.com"}
      })

      args = stored_args()

      refute inspect(args) =~ "secret@example.com"

      assert %{
               "aggregate" => %{"email" => "**redacted**"},
               "changes" => %{"email" => "**redacted**"},
               "initial_data" => %{"email" => "**redacted**"}
             } = args
    end
  end

  describe "Worker.perform/1" do
    test "when the job was redacted, hands the masked values to the handler" do
      user = insert_user!(%{name: "John", email: "old@example.com"})

      assert {:ok, %User{}} =
               user
               |> User.changeset(%{email: "secret@example.com"})
               |> Repo.update(success_event: UserUpdatedRedacted)

      assert [job] = all_enqueued(worker: Worker)

      assert {:ok,
              %UserUpdatedRedacted{
                changes: %{"email" => "**redacted**"},
                initial_data: %{"email" => "**redacted**"}
              }} = Worker.perform(job)
    end
  end
end
