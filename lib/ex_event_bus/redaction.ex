defmodule ExEventBus.Redaction do
  @moduledoc """
  Masks the fields an event declares with its `redact` option.

      defevent(UserUpdated, redact: [:password, profile: [:ssn]])

  A bare field masks its whole value. `field: [...]` goes down into the map,
  struct or list of them that the field holds.
  """

  @options [:redact]

  @doc false
  @spec compile_spec!(event :: module, opts :: Keyword.t()) :: map
  def compile_spec!(event, opts) do
    if not Keyword.keyword?(opts) do
      raise ArgumentError, "options of #{inspect(event)} must be a keyword list"
    end

    case Keyword.keys(opts) -- @options do
      [] ->
        :ok

      [unknown | _] ->
        raise ArgumentError, "unknown option #{inspect(unknown)} for #{inspect(event)}"
    end

    case Keyword.get(opts, :redact, []) do
      entries when is_list(entries) ->
        normalize(entries, event)

      other ->
        raise ArgumentError,
              "redact must be a list of fields for #{inspect(event)}, got: #{inspect(other)}"
    end
  end

  defp normalize(entries, event) do
    Enum.reduce(entries, %{}, fn entry, spec -> add_entry(spec, entry, event) end)
  end

  defp add_entry(spec, field, _event) when is_atom(field) and field not in [nil, true, false],
    do: Map.put(spec, Atom.to_string(field), :mask)

  defp add_entry(spec, {field, [_ | _] = entries}, event)
       when is_atom(field) and field not in [nil, true, false] do
    nested = normalize(entries, event)
    Map.update(spec, Atom.to_string(field), nested, &merge(&1, nested))
  end

  defp add_entry(_spec, entry, event) do
    raise ArgumentError,
          "invalid redact entry #{inspect(entry)} for #{inspect(event)}: " <>
            "expected a field name or {field, [nested fields]}"
  end

  defp merge(:mask, _nested), do: :mask
  defp merge(_nested, :mask), do: :mask
  defp merge(left, right), do: Map.merge(left, right, fn _field, l, r -> merge(l, r) end)
end
