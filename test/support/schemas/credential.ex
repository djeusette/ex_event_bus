defmodule ExEventBus.Schemas.Credential do
  @moduledoc """
  Embedded schema with redacted fields, which can hold others of its kind
  """

  use Ecto.Schema

  embedded_schema do
    field(:label, :string)
    field(:secret, :string, redact: true)
    field(:typed_secret, :string, virtual: true, redact: true)
    field(:details, :map, redact: true)
    field(:extra, :any, virtual: true)

    embeds_one(:child, __MODULE__, on_replace: :delete)
    embeds_many(:children, __MODULE__, on_replace: :delete)
  end
end
