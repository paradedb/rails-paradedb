# frozen_string_literal: true

require_relative "parade_db/version"
require_relative "parade_db/errors"
require_relative "parade_db/vector"
require_relative "parade_db/query_builder"
require_relative "parade_db/index"
require_relative "parade_db/aggregations"
require_relative "parade_db/proximity"
require_relative "parade_db/query"
require_relative "parade_db/diagnostics"
require_relative "parade_db/migration_helpers"
require_relative "parade_db/model"
require_relative "parade_db/search_methods"
require_relative "parade_db/tokenizer"

module ParadeDB
  FacetQueryError = Errors::FacetQueryError
  InvalidIndexDefinition = Errors::InvalidIndexDefinition
  UnsupportedAdapterError = Errors::UnsupportedAdapterError
  MethodCollisionError = Errors::MethodCollisionError
  FieldNotIndexed = Errors::FieldNotIndexed
  IndexClassNotFoundError = Errors::IndexClassNotFoundError
  IndexDriftError = Errors::IndexDriftError

  module_function

  def paradedb_indexes(connection: ActiveRecord::Base.connection)
    Diagnostics.indexes(connection: connection)
  end

  def paradedb_index_created_at(index, connection: ActiveRecord::Base.connection)
    Diagnostics.index_created_at(index, connection: connection)
  end

  def paradedb_index_segments(index, connection: ActiveRecord::Base.connection)
    Diagnostics.index_segments(index, connection: connection)
  end

  def paradedb_synonym_expansion(index, input, connection: ActiveRecord::Base.connection)
    Diagnostics.synonym_expansion(index, input, connection: connection)
  end

  def paradedb_verify_index(index, **options)
    Diagnostics.verify_index(index, **options)
  end

  def paradedb_verify_all_indexes(**options)
    Diagnostics.verify_all_indexes(**options)
  end

  def index_validation_mode
    @index_validation_mode ||= :off
  end

  def index_validation_mode=(mode)
    valid_modes = %i[warn raise off]
    normalized =
      case mode
      when Symbol
        mode
      when String
        stripped = mode.strip
        raise ArgumentError, "index_validation_mode must be one of: #{valid_modes.join(', ')}" if stripped.empty?

        stripped.to_sym
      else
        raise ArgumentError, "index_validation_mode must be one of: #{valid_modes.join(', ')}"
      end

    if valid_modes.include?(normalized)
      @index_validation_mode = normalized
      return
    end

    raise ArgumentError, "index_validation_mode must be one of: #{valid_modes.join(', ')}"
  end

  def ensure_postgresql_adapter!(connection, context:)
    adapter_name = connection.adapter_name.to_s
    normalized = adapter_name.downcase
    return if normalized.include?("postgres") || normalized.include?("postgis")

    raise Errors::UnsupportedAdapterError,
          "#{context} only supports PostgreSQL. Current adapter: #{adapter_name.inspect}"
  end

  def regex_term(pattern, max_expansions: nil)
    Proximity::RegexTerm.new(pattern, max_expansions: max_expansions)
  end

  def prox_not(include_term, exclude_term, pre_distance: nil, post_distance: nil)
    proximity(Proximity::NotTerm.new(include_term, exclude_term, pre_distance, post_distance))
  end

  def proximity(*terms)
    Proximity::Clause.new(*terms)
  end

  def dismax(first, second, *others, tie_breaker: 0)
    QueryBuilder.new.dismax(first, second, *others, tie_breaker: tie_breaker)
  end

  def boost(value, factor)
    QueryBuilder.new.boost(value, factor)
  end

  def constant(value, score)
    QueryBuilder.new.constant(value, score)
  end

  def fuzzy(value, distance, prefix: nil, transposition_cost_one: nil)
    QueryBuilder.new.fuzzy(value, distance, prefix: prefix, transposition_cost_one: transposition_cost_one)
  end

  def slop(value, distance)
    QueryBuilder.new.slop(value, distance)
  end

  def tokenize(value, tokenizer)
    QueryBuilder.new.tokenize(value, tokenizer)
  end

  def expand(text, rules, column)
    QueryBuilder.new.expand(text, rules, column)
  end

  private_constant :QueryBuilder
end
