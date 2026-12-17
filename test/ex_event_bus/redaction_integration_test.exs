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

  @secret_email "secret@example.com"

  setup do
    :ok = Sandbox.checkout(Repo)

    TestEventBus.clear_subscribers()
    {:ok, _bus} = start_supervised({TestEventBus, []})
    {:ok, _handler} = start_supervised({IntegrationTestEventHandler, [event_bus: TestEventBus]})

    :ok
  end

  defp insert_user!(attrs \\ %{}) do
    %User{}
    |> User.changeset(Map.merge(%{name: "John", email: "old@example.com"}, attrs))
    |> Repo.insert!()
  end

  defp stored_args do
    assert [%Oban.Job{args: args}] = all_enqueued(worker: Worker)
    refute inspect(args) =~ @secret_email
    args
  end

  describe "Repo.update/2 with an event that declares fields to redact" do
    test "stores the declared fields masked in changes, initial_data and aggregate" do
      user = insert_user!()

      assert {:ok, %User{email: @secret_email}} =
               user
               |> User.changeset(%{name: "Jane", email: @secret_email})
               |> Repo.update(success_event: UserUpdatedRedacted)

      assert %{
               "changes" => %{"name" => "Jane", "email" => "**redacted**"},
               "initial_data" => %{"name" => "John", "email" => "**redacted**"},
               "aggregate" => %{"name" => "Jane", "email" => "**redacted**"}
             } = stored_args()
    end

    test "when a declared field is the only change, still publishes the event" do
      user = insert_user!()

      assert {:ok, %User{}} =
               user
               |> User.changeset(%{email: @secret_email})
               |> Repo.update(success_event: UserUpdatedRedacted)

      assert %{"changes" => %{"email" => "**redacted**"}} = stored_args()
    end

    test "masks the declared fields of nested associations" do
      user = insert_user!(%{profile: %{bio: "old bio"}, posts: [%{title: "old title"}]})
      [post] = user.posts

      assert {:ok, %User{}} =
               user
               |> User.changeset(%{
                 email: @secret_email,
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

  describe "publish/1 with an event that declares fields to redact" do
    test "stores the declared fields masked" do
      TestEventBus.publish(%UserUpdatedRedacted{
        aggregate: %{"email" => @secret_email},
        changes: %{email: @secret_email},
        initial_data: %{email: "old@example.com"}
      })

      assert %{
               "aggregate" => %{"email" => "**redacted**"},
               "changes" => %{"email" => "**redacted**"},
               "initial_data" => %{"email" => "**redacted**"}
             } = stored_args()
    end
  end

  describe "Worker.perform/1 with a redacted job" do
    test "hands the masked values to the handler" do
      user = insert_user!()

      user
      |> User.changeset(%{email: @secret_email})
      |> Repo.update(success_event: UserUpdatedRedacted)

      assert [job] = all_enqueued(worker: Worker)

      assert {:ok, %UserUpdatedRedacted{changes: %{"email" => "**redacted**"}}} =
               Worker.perform(job)
    end
  end
end
