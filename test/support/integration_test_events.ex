defmodule ExEventBus.IntegrationTestEvents do
  @moduledoc """
  Test events for integration tests
  """

  use ExEventBus.Event

  defevents([UserCreated, UserUpdated, UserDeleted])

  defevent(UserCreatedRedacted, redact: [:email])
  defevent(UserUpdatedRedacted, redact: [:email, profile: [:bio], posts: [:title]])
  defevent(UserUpdatedNameRedacted, redact: [:name])
  defevent(UserDeletedRedacted, redact: [:email])
end
