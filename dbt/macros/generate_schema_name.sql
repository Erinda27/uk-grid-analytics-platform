{% macro generate_schema_name(custom_schema_name, node) -%}
    {# Route each model to the correct Snowflake schema, ignoring the
       profile default. The node's configured schema (staging/intermediate/marts)
       becomes the schema name, uppercased. CI builds add a run-specific suffix. #}
    {%- set target_schema = custom_schema_name | upper if custom_schema_name else target.schema | upper -%}
    {{ target_schema }}
{%- endmacro %}
