{#
    Predicate for incremental models that load only rows Fivetran has re-synced.

      outer_expr    the sync-time expression in the model being built
      target_column the column in the already-built table that stores that time

    Returns: outer_expr > (largest stored time, minus the lookback window).
    Variable incremental_lookback_hours (default 6) is the safety margin for late-committed rows.

    If the built table does not have target_column yet (the first run after the column was
    added), it returns 1 = 1 so the whole table is rebuilt once and the column is back-filled.
#}
{% macro column_exists(relation, column_name) %}
    {{- return((column_name | lower) in (adapter.get_columns_in_relation(relation) | map(attribute='name') | map('lower') | list)) -}}
{% endmacro %}

{% macro watermark_predicate(outer_expr, target_column) %}
    {%- if column_exists(this, target_column) -%}
        {{ outer_expr }} > (
            select coalesce(
                {{ dbt.dateadd('hour', -1 * var('incremental_lookback_hours', 6), 'max(' ~ target_column ~ ')') }},
                cast('1900-01-01' as timestamp)
            )
            from {{ this }}
        )
    {%- else -%}
        1 = 1
    {%- endif -%}
{% endmacro %}
