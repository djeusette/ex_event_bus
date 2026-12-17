defmodule ExEventBus.TestEvents do
  @moduledoc """
  Defines events for test purposes
  """

  use ExEventBus.Event

  defevent(TestEvent)
  defevent(RaiseEvent)
  defevents([TestEvent1, TestEvent2])

  defevent(RedactedEvent,
    redact: [:password, profile: [:ssn], posts: [:secret, author: [:email]]]
  )

  defevents([PlainListedEvent, {RedactedListedEvent, redact: [:token]}])
end
