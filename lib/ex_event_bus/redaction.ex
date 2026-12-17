defmodule ExEventBus.Redaction do
  @moduledoc """
  Masks the fields an event declares with its `redact` option.

      defevent(UserUpdated, redact: [:password, profile: [:ssn]])

  A bare field masks its whole value. `field: [...]` goes down into the map,
  struct or list of them that the field holds.
  """

  @options [:redact]
  @redacted "**redacted**"

  @doc """
  Returns the event with the fields its module declares masked as
  `"**redacted**"` in its `aggregate`, `changes` and `initial_data`.

  A masked field keeps its key, and `nil` stays `nil`. Atom and string keys
  both match. A struct stays the same struct. An event whose module declares
  no field is returned unchanged.
  """
  @spec redact(event :: ExEventBus.Event.t()) :: ExEventBus.Event.t()
  def redact(%module{} = event) do
    case spec(module) do
      spec when map_size(spec) == 0 ->
        event

      spec ->
        aggregate = mask(event.aggregate, spec)
        changes = mask(event.changes, spec)
        initial_data = mask(event.initial_data, spec)

        %{event | aggregate: aggregate, changes: changes, initial_data: initial_data}
    end
  end

  defp spec(module), do: read_spec(module, redact_spec_defined?(module))

  defp read_spec(module, true), do: module.__redact__()
  defp read_spec(_module, false), do: %{}

  defp redact_spec_defined?(module),
    do: Code.ensure_loaded?(module) and function_exported?(module, :__redact__, 0)

  defp mask(nil, _spec), do: nil
  defp mask(list, spec) when is_list(list), do: Enum.map(list, &mask(&1, spec))

  defp mask(map, spec) when is_map(map) do
    map
    |> Map.keys()
    |> Enum.reduce(map, fn key, acc ->
      case Map.fetch(spec, field_name(key)) do
        {:ok, field_spec} -> Map.update!(acc, key, &mask_field(&1, field_spec))
        :error -> acc
      end
    end)
  end

  # A nested path that meets a plain value masks it rather than publish it.
  defp mask(_value, _spec), do: @redacted

  defp mask_field(nil, _field_spec), do: nil
  defp mask_field(_value, :mask), do: @redacted
  defp mask_field(value, nested_spec), do: mask(value, nested_spec)

  defp field_name(key) when is_atom(key), do: Atom.to_string(key)
  defp field_name(key) when is_binary(key), do: key
  defp field_name(_key), do: nil

  @doc false
  @spec compile_spec!(event :: module, opts :: Keyword.t()) :: map
  def compile_spec!(event, opts) do
    opts
    |> validate_options!(event, Keyword.keyword?(opts))
    |> Keyword.get(:redact, [])
    |> normalize(event)
  end

  defp validate_options!(opts, event, true) do
    case Keyword.keys(opts) -- @options do
      [] ->
        opts

      [unknown | _] ->
        raise ArgumentError, "unknown option #{inspect(unknown)} for #{inspect(event)}"
    end
  end

  defp validate_options!(_opts, event, false),
    do: raise(ArgumentError, "options of #{inspect(event)} must be a keyword list")

  defp normalize(entries, event) when is_list(entries),
    do: Enum.reduce(entries, %{}, fn entry, spec -> add_entry(spec, entry, event) end)

  defp normalize(other, event) do
    raise ArgumentError,
          "redact must be a list of fields for #{inspect(event)}, got: #{inspect(other)}"
  end

  # `__struct__` is refused: masking it would replace a struct's tag and break the struct.
  defp add_entry(spec, field, _event)
       when is_atom(field) and field not in [nil, true, false, :__struct__],
       do: Map.put(spec, Atom.to_string(field), :mask)

  defp add_entry(spec, {field, [_ | _] = entries}, event)
       when is_atom(field) and field not in [nil, true, false, :__struct__] do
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
