# Changelog

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.24.0] - 2026-12-29

### Added

- Combine search predicates with `pdb.dismax` and an optional tie breaker.
- Index JSON fields with ordered `pdb.json_dynamic` rules.

## [0.23.0] - 2026-12-21

### Removed

- **Breaking:** Dropped support for Rails 7.2. Rails 8.0 or later is now required.

## [0.22.0] - 2026-12-21

### Added

- Pass `select_group_fields: false` to `aggregate_by` to return only the aggregates while still grouping by the specified fields.

## [0.21.0] - 2026-12-20

### Added

- Read the creation time of an index with `ParadeDB::Diagnostics.index_created_at`. Older indexes may return a null timestamp.
- Search an indexed field alias with `MockItem.search(:description, field_alias: "description_simple").match_any("shoes")`.

## [0.20.0] - 2026-12-20

### Fixed

- Apply the boost to the regex query in `.regex(ParadeDB.boost("key.*", 2))`. You can also write `.regex("key.*", boost: 2)`.

## [0.19.0] - 2026-12-15

### Changed

- **Breaking:** Require ParadeDB / pg_search 0.28.1 or newer.
- `ParadeDB::Diagnostics.vector_info`, `vector_config` and `vector_estimator_info` call the `pdb` functions in place of the `paradedb` ones, which ParadeDB has deprecated.

### Fixed

- Support ranked search on tables without a primary key.
- Preserve quoted literals and named regex patterns when dumping indexes to Ruby.
- Allow snippet options to be set independently.

## [0.18.0] - 2026-12-08

### Removed

- **Breaking:** Remove the `fast`, `record`, `normalizer` and `expand_dots` field options. They wrote the `text_fields`, `json_fields`, `numeric_fields`, `boolean_fields`, `datetime_fields` and `range_fields` index options, which ParadeDB has deprecated. For columnar storage on a text or JSON field, pass `columnar: true` in the tokenizer options, for example `ParadeDB::Tokenizer.unicode_words(options: { columnar: true })`.

- **Breaking:** Drop support for indexes using the legacy `bm25` access method. Rails index discovery and schema dumps now recognize only the `paradedb` access method.

## [0.17.0] - 2026-12-08

### Added

- Support for PostgreSQL 19.
- Support for native `pdb.vector` columns alongside existing pgvector columns.
- Support for proximity exclusion with `pdb.prox_not`.
- Synonym expansion diagnostics for inspecting tokens and their alternatives.

### Changed

- **Breaking:** Require ParadeDB / pg_search 0.28.0 or newer.
- The pgvector extension is now optional.
- **Breaking:** `t.vector` now creates a native `pdb.vector` column. For indexes on existing pgvector columns, add `pgvector: true` alongside the metric.

### Removed

- **Breaking:** Remove the scalar `search(:field).range` helper. Use Active Record filters such as `where(rating: 3...5)` instead. Use `range_term` to query PostgreSQL range columns.

## [0.16.0] - 2026-11-21

### Changed

- **Breaking:** Require Ruby 3.4 or newer.

## [0.15.0] - 2026-11-19

### Added

- Synonym search using `ParadeDB.expand`, which builds the `pdb.expand` subquery for `match_any`, `match_all`, `phrase` and `parse`.
- `with_score_explanation`, which explains the BM25 score of a row as `search_score_explanation`.

### Changed

- **Breaking:** Require ParadeDB 0.27.0 or newer.
- **Breaking:** Rename the index option `max_leaf_size` to `target_leaf_size` and replace `vector_fields` with `quantization` for ParadeDB 0.27.0.

## [0.14.0] - 2026-10-16

### Added

- Cross-group facets using `relation.builder.combine_agg` with Arel `over`.

### Changed

- **Breaking:** Require ParadeDB 0.26.2 or newer.

## [0.13.0] - 2026-10-07

### Added

- Index partitioning, target segment count, and vector quantization configuration.
- Vector storage, configuration, and estimator diagnostics, plus aggregation visibility modes.
- Snippet-position pagination with `limit` and `offset`.
- Index layer sizes, background layer sizes, and mutable segment row limits.
- Index search tokenizer configuration.

### Changed

- **Breaking:** Remove the key-field setting from index definitions, migration helpers, and schema dumps. Query helpers use the model primary key. Require ParadeDB 0.26.0 or newer.
- **Breaking:** Update vector index build options to `training_sample_ratio` and `max_leaf_size` for ParadeDB 0.26.0 and remove the obsolete cluster replication option.

## [0.12.0] - 2026-08-13

### Changed

- **BREAKING**: Search modifiers are now composable functions: `ParadeDB.boost`, `ParadeDB.constant`, `ParadeDB.fuzzy`, `ParadeDB.slop`, and `ParadeDB.tokenize`. Pass the wrapped value to search methods instead of using modifier keyword arguments.
- **BREAKING**: Removed the public `ParadeDB::Arel` builder, Arel attribute predications, and `Model.paradedb_arel`. ParadeDB queries now use a private builder composed from standard Active Record nodes.

## [0.11.0] - 2026-08-04

### Added

- Vector index build options `centroid_ratio`, `training_samples_per_centroid`, and `cluster_replication` in `ParadeDB::Index` `index_options` and `add_paradedb_index` (pg_search 0.25.0+). They are emitted in the `WITH (...)` clause and round-tripped through the schema dumper.

## [0.10.0] - 2026-08-04

### Added

- Native pgvector `vector(n)` column support: ActiveRecord attribute type, `t.vector` / `add_column :table, :col, :vector, limit: n` migration DSL, and `schema.rb` dumping — no `neighbor` gem required.
- Vector fields in ParadeDB indexes via `embedding: { metric: :l2 | :cosine | :ip }` in `ParadeDB::Index` fields and `add_paradedb_index`, emitted as `vector_l2_ops` / `vector_cosine_ops` / `vector_ip_ops` opclasses and round-tripped through the schema dumper.
- `Model.nearest(column, vector, metric: nil)` for Top-K vector search. Orders by the pgvector distance operator (`<->`, `<=>`, `<#>`), defaults the metric from the index definition, and adds `key_field @@@ pdb.all()` when the relation has no ParadeDB predicate.
- `l2_distance` / `cosine_distance` / `inner_product` / `vector_distance` Arel builder methods and `pdb_l2_distance` / `pdb_cosine_distance` / `pdb_inner_product` / `pdb_vector_distance` attribute predications.
- `examples/vector_search` example. `examples/hybrid_rrf` now uses the native vector support instead of `neighbor`, and `examples/rag` retrieval combines full-text search with `nearest`.

### Changed

- **BREAKING**: Renamed the `bm25`-named migration helpers to `paradedb`: `add_bm25_index` is now `add_paradedb_index`, `remove_bm25_index` is now `remove_paradedb_index`, and `reindex_bm25` is now `reindex_paradedb_index`. The old names were removed; update migrations and `schema.rb` files to the new names.
- **BREAKING**: Index creation always emits `USING paradedb`, which requires pg_search 0.25.0+. There is no option to select the legacy `bm25` access method.
- **BREAKING**: The default index name is now `<table>_search_idx` (previously `<table>_bm25_idx`), and the index generator emits `Create<Model>SearchIndex` migrations named `create_<table>_search_index.rb`.

## [0.9.0] - 2026-07-14

### Added

- Allow SQL/Arel function nodes as `match_all` and `match_any` query arguments.

### Changed

- **BREAKING**: Restrict match APIs to a single query argument.
- **BREAKING**: Rename relation query methods `matching_all` and `matching_any`
  to `match_all` and `match_any`.

### Removed

- **BREAKING**: Removed max_term_freq from the more_like_this API.

## [0.8.0] - 2026-06-15

### Changed

- **BREAKING**: The `Tokenizer` class is now namespaced as `ParadeDB::Tokenizer`. Update references from `Tokenizer.simple(...)` to `ParadeDB::Tokenizer.simple(...)`. Schema dumps (`schema.rb`) now emit the fully-qualified constant.

## [0.7.0] - 2026-04-21

### Changed

- **BREAKING**: Use function based approach for specifying tokenizers: `Tokenizer.simple(options: {alias: "description_simple"})`

## [0.6.0] - 2026-04-14

### Added

- Support concurrent BM25 index creation via `concurrently:` in `create_paradedb_index` and `add_bm25_index`

## [0.5.0] - 2026-04-14

### Added

- Support partial indexes via `where:` in `add_bm25_index` and `ParadeDB::Index`

### Fixed

- Allow aliased indexed expressions like `"(rating + 1)" => { alias: "rating" }`

## [0.4.0] - 2026-04-09

### Changed

- Removed unnecessary validation from non-exact aggregate queries without `over()`
- `change` migrations now auto-reverse `create_paradedb_index` and `add_bm25_index`, while irreversible ParadeDB migration helpers raise explicit rollback errors

## [0.3.0] - 2026-03-23

### Removed

- **BREAKING**: Removed `has_paradedb_index` class attribute. It had no
  effect on library behavior. Remove `self.has_paradedb_index = true`
  from your models.

### Changed

- **BREAKING**: `near` now accepts a chainable `ParadeDB.proximity(...).within(...)`
  clause to support the full proximity API

## [0.2.0] - 2026-03-13

### Added

- Rails 7.2 support and CI coverage
- New search/query APIs: `regex_phrase`, `phrase_prefix`, `parse`,
  grouped `aggregate_by`, and `ParadeDB::Query.regex`
- Expanded snippet support with `with_snippets` and
  `with_snippet_positions`
- ParadeDB diagnostics helpers:
  `paradedb_indexes`, `paradedb_index_segments`,
  `paradedb_verify_index`, and `paradedb_verify_all_indexes`
- Additional aggregation helpers:
  `percentiles`, `histogram`, `date_histogram`, `top_hits`, and
  `filtered`
- Support for passing regexes into proximity queries using
  `ParadeDB.regex_term`

### Changed

- Fuzzy search controls are now flattened across the relation and Arel
  DSLs with direct `distance`, `prefix`, and
  `transposition_cost_one` options
- `matching_all` and `matching_any` now accept explicit `tokenizer:`
  overrides
- Runtime index validation now includes index-class discovery, drift
  checks, indexed-field validation, and model helpers for
  `paradedb_index_classes`, `paradedb_indexed_fields`,
  `paradedb_key_field`, and `paradedb_index_name`
- Facet and aggregation APIs now support `exact:` controls for exact
  versus windowed execution
- README, examples, and Arel documentation were expanded to cover the
  newer query, snippet, aggregation, and diagnostics APIs

### Fixed

- Search/runtime tokenizer handling now renders tokenizer SQL safely and
  validates unsupported tokenizer and facet combinations earlier

### Removed

- **BREAKING**: `near_regex` has been removed in favor of calling
  `near` with a regex argument using `ParadeDB.regex_term`

## [0.1.0] - 2026-02-07

### Added

- Initial `rails-paradedb` release.
- ActiveRecord model integration with ParadeDB entrypoints:
  `search`, `more_like_this`, `with_facets`, `facets`, `with_agg`,
  and `facets_agg`
- ActiveRecord relation search API with ParadeDB operators:
  `matching_all`, `matching_any`, `excluding`, `phrase`, `fuzzy`, `regex`,
  `term`, `near`, `phrase_prefix`, `more_like_this`, `parse`, `match_all`
- `exists`, `range`, and `term_set` helpers across relation and Arel DSLs
- `with_score` and `with_snippet` decorators
- Highlighting expansion with `with_snippets` and
  `with_snippet_positions`
- Faceting support: `facets` and `with_facets`
- Named aggregation helpers:
  `ParadeDB::Aggregations`, `facets_agg`, `with_agg`, and `aggregates`
- Arel integration with custom builder and visitor support
- BM25 index DSL with multi-tokenizer field configs, per-field options,
  tokenizer aliases, and `index_options`
- Migration helper support for creating/replacing/removing/reindexing BM25
  indexes (`create_paradedb_index`, `replace_paradedb_index`,
  `add_bm25_index`, `remove_bm25_index`, and `reindex_bm25`)
- Runtime safety checks for PostgreSQL adapter compatibility, index drift
  validation mode (`:off`, `:warn`, `:raise`), field-index validation, and
  class method collision detection
- PostgreSQL adapter guards and integration test suite
- Runnable examples for quickstart, faceted search, autocomplete,
  more-like-this, hybrid RRF, and RAG

### Changed

- `with_agg`/`facets_agg` now execute one `pdb.agg(...)` call per named
  aggregation to match ParadeDB aggregate parser constraints
- README coverage was tightened for query and highlighting APIs

### Fixed

- Schema dump/load round-trip for tokenizer configuration and index options
  (including `target_segment_count`)

[0.24.0]: https://github.com/paradedb/rails-paradedb/compare/v0.23.0...v0.24.0
[0.21.0]: https://github.com/paradedb/rails-paradedb/compare/v0.20.0...v0.21.0
[0.20.0]: https://github.com/paradedb/rails-paradedb/compare/v0.19.0...v0.20.0
[0.19.0]: https://github.com/paradedb/rails-paradedb/compare/v0.18.0...v0.19.0
[0.18.0]: https://github.com/paradedb/rails-paradedb/compare/v0.17.0...v0.18.0
[0.17.0]: https://github.com/paradedb/rails-paradedb/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/paradedb/rails-paradedb/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/paradedb/rails-paradedb/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/paradedb/rails-paradedb/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.13.0
[0.12.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.12.0
[0.11.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.11.0
[0.10.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.10.0
[0.9.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.9.0
[0.8.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.8.0
[0.7.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.7.0
[0.6.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.6.0
[0.5.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.5.0
[0.4.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.4.0
[0.3.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.3.0
[0.2.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.2.0
[0.1.0]: https://github.com/paradedb/rails-paradedb/releases/tag/v0.1.0
