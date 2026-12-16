defmodule ExEventBus.EctoRepoWrapper do
  @moduledoc """
  Wraps the Ecto Repo functions to add event support with the same interface

  A field marked `redact: true` in its schema is published as `"**redacted**"`
  in the event's `changes` and `initial_data`. Its key stays, and `nil` stays
  `nil`.
  """

  @redacted "**redacted**"

  def add_changes_to_event_opts(opts, %{} = changes) do
    updated_event_opts =
      opts
      |> Keyword.get(:event_opts, [])
      |> Keyword.put(:changes, changes)

    Keyword.put(opts, :event_opts, updated_event_opts)
  end

  def add_initial_data_to_event_opts(opts, %{} = initial_data) do
    updated_event_opts =
      opts
      |> Keyword.get(:event_opts, [])
      |> Keyword.put(:initial_data, initial_data)

    Keyword.put(opts, :event_opts, updated_event_opts)
  end

  def get_changes(%Ecto.Changeset{data: data, changes: changes}) do
    redact_fields = redact_fields(data)

    Map.new(changes, fn {key, value} ->
      {key, redact_value(get_nested_changes(value), key, redact_fields)}
    end)
  end

  def get_changes(value), do: value

  defp get_nested_changes(%Ecto.Changeset{} = changeset), do: get_changes(changeset)

  defp get_nested_changes(list) when is_list(list) do
    Enum.map(list, &get_nested_changes/1)
  end

  defp get_nested_changes(value), do: value

  def get_initial_data(%Ecto.Changeset{data: data, changes: changes}) do
    redact_fields = redact_fields(data)

    for {key, new_value} <- changes, into: %{} do
      initial_value = data |> Map.get(key) |> get_initial_value(new_value)
      {key, redact_value(initial_value, key, redact_fields)}
    end
  end

  defp get_initial_value(%Ecto.Association.NotLoaded{__cardinality__: :one}, _new_value),
    do: nil

  defp get_initial_value(%Ecto.Association.NotLoaded{__cardinality__: :many}, _new_value),
    do: []

  defp get_initial_value(initial_struct, %Ecto.Changeset{} = new_changeset)
       when is_struct(initial_struct) do
    # For has_one associations: extract only changed fields
    # Only process if it's an Ecto schema (has __schema__/1 function)
    if ecto_schema?(initial_struct.__struct__) do
      extract_changed_fields(initial_struct, new_changeset)
    else
      # Not an Ecto schema - return as-is
      initial_struct
    end
  end

  defp get_initial_value(initial_list, new_list)
       when is_list(initial_list) and is_list(new_list) do
    # Check if this is a primitive array field or has_many association
    # Association items are Ecto schemas (have __schema__/1 function)
    # Primitive arrays contain strings, integers, UUIDs, etc.
    if has_schema_function?(new_list) do
      # For has_many associations: mirror the changes structure
      # Extract only changed fields for each item, matching by position
      Enum.with_index(new_list)
      |> Enum.map(&extract_initial_for_item(&1, initial_list))
    else
      # Primitive array field - return initial value as-is
      initial_list
    end
  end

  defp get_initial_value(value, _new_value), do: value

  defp extract_changed_fields(initial_struct, %Ecto.Changeset{} = changeset) do
    changed_fields = Map.keys(changeset.changes)
    redact_fields = redact_fields(initial_struct)

    for field <- changed_fields, into: %{} do
      {field, redact_value(Map.get(initial_struct, field), field, redact_fields)}
    end
  end

  defp extract_initial_for_item({new_changeset, index}, initial_list) do
    # Get corresponding initial struct by position, or use empty struct if new item
    initial_struct = Enum.at(initial_list, index, %{})

    if is_map(initial_struct) and map_size(initial_struct) > 0 do
      extract_changed_fields(initial_struct, new_changeset)
    else
      # New item - no initial values
      %{}
    end
  end

  defp has_schema_function?(list) when is_list(list) do
    case List.first(list) do
      nil -> false
      %Ecto.Changeset{data: data} -> ecto_schema?(data.__struct__)
      item when is_struct(item) -> ecto_schema?(item.__struct__)
      _ -> false
    end
  end

  defp redact_value(nil, _field, _redact_fields), do: nil

  defp redact_value(value, field, redact_fields) do
    if field in redact_fields, do: @redacted, else: redact_records(value)
  end

  defp redact_records(list) when is_list(list), do: Enum.map(list, &redact_records/1)

  defp redact_records(%module{} = struct) do
    if ecto_schema?(module), do: redact_record(struct), else: struct
  end

  defp redact_records(%{} = map) do
    Map.new(map, fn {key, value} -> {key, redact_records(value)} end)
  end

  defp redact_records(value), do: value

  defp redact_record(%module{} = record) do
    redact_fields = module.__schema__(:redact_fields)
    fields = record |> Map.from_struct() |> Map.keys()

    Enum.reduce(fields, record, fn field, acc ->
      Map.update!(acc, field, &redact_value(&1, field, redact_fields))
    end)
  end

  defp redact_fields(%module{}) do
    if ecto_schema?(module), do: module.__schema__(:redact_fields), else: []
  end

  defp redact_fields(_data), do: []

  # `function_exported?/3` alone is false for a module that is not loaded yet,
  # which would publish the value.
  defp ecto_schema?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__schema__, 1)
  end

  def should_publish_event?(
        record,
        operation,
        opts
      )
      when operation in [:insert, :insert!] do
    no_event_on_upsert_update = Keyword.get(opts, :no_event_on_upsert_update, false)

    with true <- no_event_on_upsert_update,
         %{inserted_at: inserted_at, updated_at: updated_at} when inserted_at != updated_at <-
           record do
      false
    else
      _ ->
        true
    end
  end

  def should_publish_event?(
        _record,
        operation,
        opts
      )
      when operation in [:update, :update!] do
    case Keyword.get(opts, :changes) do
      %{} = changes when map_size(changes) == 0 ->
        false

      _ ->
        true
    end
  end

  def should_publish_event?(_record, _operation, _opts),
    do: true

  # `Ecto.Repo` only accepts an `Ecto.Changeset` for these functions, so the
  # wrapper defines a single changeset clause for them. A catch-all clause that
  # calls `super/2` with anything else can never succeed, and Elixir 1.20's type
  # checker reports it as "incompatible types given to super/2".
  @changeset_only_functions [:update, :update!, :insert_or_update, :insert_or_update!]

  defmacro redeffn(fun) when fun in @changeset_only_functions do
    changeset_clause(fun)
  end

  defmacro redeffn(fun) when is_atom(fun) do
    quote do
      unquote(changeset_clause(fun))
      unquote(struct_clause(fun))
    end
  end

  defp changeset_clause(fun) do
    quote do
      def unquote(fun)(%Ecto.Changeset{} = changeset, opts) do
        wrapped_fun = fn -> super(changeset, opts) end

        wrap_repo_function(
          wrapped_fun,
          opts
          |> add_changes_to_event_opts(get_changes(changeset))
          |> add_initial_data_to_event_opts(get_initial_data(changeset)),
          unquote(fun)
        )
      end
    end
  end

  defp struct_clause(fun) do
    quote do
      def unquote(fun)(struct, opts) when is_struct(struct) do
        wrapped_fun = fn -> super(struct, opts) end

        wrap_repo_function(
          wrapped_fun,
          opts
          |> add_changes_to_event_opts(%{})
          |> add_initial_data_to_event_opts(%{}),
          unquote(fun)
        )
      end
    end
  end

  defmacro __using__(opts) do
    if not Keyword.has_key?(opts, :ex_event_bus) do
      raise ArgumentError, "EctoRepoWrapper requires a :ex_event_bus option to be set"
    end

    quote bind_quoted: [opts: opts], location: :keep do
      import ExEventBus.EctoRepoWrapper

      @event_bus Keyword.fetch!(opts, :ex_event_bus)

      if Code.ensure_loaded?(Ecto.Repo) do
        alias Ecto.Multi

        defoverridable delete: 2,
                       delete!: 2,
                       insert: 2,
                       insert!: 2,
                       update: 2,
                       update!: 2,
                       insert_or_update: 2,
                       insert_or_update!: 2

        redeffn(:delete)
        redeffn(:delete!)
        redeffn(:insert)
        redeffn(:insert!)
        redeffn(:update)
        redeffn(:update!)
        redeffn(:insert_or_update)
        redeffn(:insert_or_update!)

        defp wrap_repo_function(repo_func, opts, operation) when is_function(repo_func, 0) do
          success_event = Keyword.get(opts, :success_event)
          event_opts = Keyword.get(opts, :event_opts, [])

          execute_repo_function(repo_func, operation, success_event, event_opts)
        end

        defp execute_repo_function(repo_func, _operation, nil, _opts), do: repo_func.()

        defp execute_repo_function(repo_func, operation, event, opts) do
          Multi.new()
          |> Multi.run(:repo_operation, fn _repo, _state ->
            repo_func.()
          end)
          |> Multi.merge(fn %{repo_operation: result} ->
            maybe_publish_events_in_multi(result, operation, event, opts)
          end)
          |> transaction()
          |> case do
            {:ok, %{repo_operation: result}} -> {:ok, result}
            {:error, _, changeset, _} -> {:error, changeset}
          end
        end

        defp maybe_publish_events_in_multi(result, operation, event, opts) do
          if should_publish_event?(result, operation, opts) do
            changes = Keyword.get(opts, :changes)
            initial_data = Keyword.get(opts, :initial_data)
            metadata = Keyword.get(opts, :event_metadata)
            events = ExEventBus.Event.build_events(event, result, changes, initial_data, metadata)

            @event_bus.publish(Multi.new(), events)
          else
            Multi.new()
          end
        end
      end
    end
  end
end
