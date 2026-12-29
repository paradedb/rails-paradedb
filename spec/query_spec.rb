# frozen_string_literal: true

require "spec_helper"
require_relative "support/api_parameter_index"

class MockItem < ActiveRecord::Base
  include ParadeDB::Model
  self.table_name = :mock_items
end

class VectorIndexedMockItemIndex < ParadeDB::Index
  self.table_name = :mock_items
  self.index_name = :mock_items_vector_search_idx
  self.fields = {
    id: {},
    description: nil,
    embedding: { metric: :cosine }
  }
end

class VectorIndexedMockItem < ActiveRecord::Base
  include ParadeDB::Model
  self.table_name = :mock_items

  paradedb_index VectorIndexedMockItemIndex
end

RSpec.describe "UserApi" do
  before(:context) { setup_test_index }

  it "matching all with filters" do
    sql = MockItem.search(:description)
                 .match_all("running shoes")
                 .where(in_stock: true)
                 .where("mock_items.created_at IS NOT NULL")
                 .where(rating: 4..)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes')
        AND "mock_items"."in_stock" = true
        AND (mock_items.created_at IS NOT NULL)
        AND "mock_items"."rating" >= 4
    SQL

    assert_query_sql expected, sql
  end
  it "works in subqueries" do
    subquery = MockItem.where(in_stock: true).select(:id)
    sql = MockItem.search(:description).match_all("shoes").where(id: subquery).to_sql

    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes') AND "mock_items"."id" IN (SELECT "mock_items"."id" FROM mock_items WHERE "mock_items"."in_stock" = TRUE)), sql
  end
  it "chain multiple search fields and" do
    sql = MockItem.search(:description).match_all("running shoes")
                 .search(:category).phrase("Footwear")
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes') AND ("mock_items"."category" ### 'Footwear')
    SQL

    assert_query_sql expected, sql
  end
  it "matching any or semantics" do
    sql = MockItem.search(:description).match_any("wireless bluetooth").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ||| 'wireless bluetooth')), sql
  end
  it "matching all with supported tokenizers" do
    [
      ["pdb.whitespace", ParadeDB::Tokenizer.whitespace()],
      ["pdb.whitespace('alias=my_column')", ParadeDB::Tokenizer.whitespace(options: {alias: "my_column"})],
      ["pdb.unicode_words", ParadeDB::Tokenizer.unicode_words()],
      ["pdb.literal", ParadeDB::Tokenizer.literal()],
      ["pdb.literal_normalized", ParadeDB::Tokenizer.literal_normalized()],
      ["pdb.ngram(3,3)", ParadeDB::Tokenizer.ngram(3, 3)],
      ["pdb.ngram(3,3,'positions=true')", ParadeDB::Tokenizer.ngram(3, 3, options: {positions: true})],
      ["pdb.edge_ngram(2,5)", ParadeDB::Tokenizer.edge_ngram(2, 5)],
      ["pdb.simple", ParadeDB::Tokenizer.simple()],
      ["pdb.regex_pattern('.*')", ParadeDB::Tokenizer.regex_pattern(".*")],
      ["pdb.chinese_compatible", ParadeDB::Tokenizer.chinese_compatible()],
      ["pdb.lindera('chinese')", ParadeDB::Tokenizer.lindera("chinese")],
      ["pdb.icu", ParadeDB::Tokenizer.icu()],
      ["pdb.jieba", ParadeDB::Tokenizer.jieba()],
      ["pdb.source_code", ParadeDB::Tokenizer.source_code()]
    ].each do |expected, tokenizer|
      sql = MockItem.search(:description)
                   .match_all(ParadeDB.tokenize("running shoes", tokenizer))
                   .order(:id)
                   .to_sql

      assert_query_sql <<~SQL, sql
        SELECT mock_items.* FROM mock_items
        WHERE ("mock_items"."description" &&& 'running shoes'::#{expected})
        ORDER BY "mock_items"."id" ASC
      SQL
    end
  end
  it "matching all with tokenizer args" do
    sql = MockItem.search(:description).match_all(ParadeDB.tokenize("running shoes", ParadeDB::Tokenizer.whitespace(options: {lowercase: false}))).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'running shoes'::pdb.whitespace('lowercase=false'))), sql
  end
  it "matching all with sql function argument" do
    term = Arel::Nodes::NamedFunction.new("lower", [Arel::Nodes.build_quoted("SHOES")])
    sql = MockItem.search(:description).match_all(term).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& lower('SHOES'))), sql
  end
  it "matching with an arel attribute" do
    sql = MockItem.search(MockItem.arel_table[:description]).match_all("shoes").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes')), sql
  end
  it "excluding terms" do
    sql = MockItem.search(:description)
                 .match_all("shoes")
                 .excluding("cheap budget")
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes') AND (NOT ("mock_items"."description" &&& 'cheap budget'))
    SQL

    assert_query_sql expected, sql
  end
  it "or composition" do
    base = MockItem.where(in_stock: true).order(id: :desc).limit(10)
    left = base.search(:description).match_all("shoes")
    right = base.search(:category).match_all("footwear")
    sql = left.or(right).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE "mock_items"."in_stock" = TRUE AND ("mock_items"."description" &&& 'shoes' OR "mock_items"."category" &&& 'footwear') ORDER BY "mock_items"."id" DESC LIMIT 10), sql
  end
  it "phrase with slop" do
    sql = MockItem.search(:description).phrase(ParadeDB.slop("running shoes", 2)).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### 'running shoes'::pdb.slop(2))), sql
  end
  it "phrase with tokenizer" do
    sql = MockItem.search(:description).phrase(ParadeDB.tokenize("running shoes", ParadeDB::Tokenizer.whitespace())).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### 'running shoes'::pdb.whitespace)), sql
  end
  it "phrase with sql function argument" do
    phrase = Arel::Nodes::NamedFunction.new("lower", [Arel::Nodes.build_quoted("RUNNING SHOES")])
    sql = MockItem.search(:description).phrase(phrase).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### lower('RUNNING SHOES'))), sql
  end
  it "phrase with pretokenized array" do
    sql = MockItem.search(:description).phrase(%w[running shoes]).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### ARRAY['running', 'shoes'])), sql
  end
  it "fuzzy with prefix" do
    sql = MockItem.search(:description).term(ParadeDB.fuzzy("runn", 1, prefix: true)).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" === 'runn'::pdb.fuzzy(1, "true"))), sql
  end
  it "fuzzy with prefix and boost" do
    sql = MockItem.search(:description).term(ParadeDB.boost(ParadeDB.fuzzy("shose", 2, prefix: false), 2)).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" === 'shose'::pdb.fuzzy(2)::pdb.boost(2))), sql
  end
  it "rejects non-string field aliases" do
    expect { MockItem.search(:description, field_alias: 42) }.to raise_error(ArgumentError, /field_alias/)
  end

  it "matches a set of numeric ratings" do
    matches = MockItem.search(:rating).term_set(2, 4)
    expect(matches.ids).to match_array(MockItem.where(rating: [2, 4]).ids)
  end

  it "searches a field alias defined in SQL" do
    query = MockItem.search(:description, field_alias: "description_simple").match_any("shoes")
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE (("mock_items"."description"::pdb.alias('description_simple')) ||| 'shoes')), query.to_sql
    expect(query.to_a).not_to be_empty
    assert_equal query.to_sql, MockItem.paradedb_search(:description, field_alias: "description_simple").match_any("shoes").to_sql
  end

  it "quotes the field alias" do
    query = MockItem.search(:description, field_alias: "shoe's").match_any("shoes")
    expect(query.to_sql).to include("pdb.alias('shoe''s')")
  end

  it "regex" do
    sql = MockItem.search(:description).regex("run.*shoes").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.regex('run.*shoes'))), sql
  end
  it "boosts the regex query rather than its pattern" do
    search = MockItem.search(:description)
    boosted = search.regex("key.*", boost: 2)
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.regex('key.*')::pdb.boost(2))), boosted.to_sql
    assert_equal boosted.to_sql, search.regex(ParadeDB.boost("key.*", 2)).to_sql

    matches = search.regex("key.*").with_score.order(:id).to_a
    expect(matches).not_to be_empty
    expect(boosted.with_score.order(:id).map { |row| [row.id, row.search_score] })
      .to eq(matches.map { |row| [row.id, row.search_score * 2] })
  end

  it "rejects a nonnumeric regex boost" do
    expect { MockItem.search(:description).regex("key.*", boost: "high") }
      .to raise_error(ArgumentError, /factor must be numeric/)
  end

  it "rejects two boosts on the same regex" do
    expect { MockItem.search(:description).regex(ParadeDB.boost("key.*", 2), boost: 3) }
      .to raise_error(ArgumentError, /boost specified twice/)
  end

  it "regex phrase" do
    sql = MockItem.search(:description).regex_phrase("run.*", "sho.*", slop: 2, max_expansions: 100).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.regex_phrase(ARRAY['run.*', 'sho.*'], slop => 2, max_expansions => 100))), sql
  end
  it "term exact" do
    sql = MockItem.search(:description).term("shoes").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" === 'shoes')), sql
  end
  it "term set" do
    sql = MockItem.search(:category).term_set("audio", "footwear").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."category" @@@ pdb.term_set(ARRAY['audio', 'footwear']))), sql
  end
  it "near proximity" do
    sql = MockItem.search(:description).near(ParadeDB.proximity("sleek").within(1, "shoes")).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ ('sleek' ## 1 ## 'shoes'))), sql
  end
  it "runs proximity exclusion" do
    query = MockItem.search(:description).near(ParadeDB.prox_not("shoes", "running", pre_distance: 0))
    expect(query.to_sql).to include("pdb.prox_not('shoes', 'running', 0, NULL)")
    query.to_a
  end

  it "near ordered proximity" do
    sql = MockItem.search(:description).near(ParadeDB.proximity("sleek").within(1, "shoes", ordered: true)).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ ('sleek' ##> 1 ##> 'shoes'))), sql
  end
  it "near array proximity" do
    sql = MockItem.search(:description).near(ParadeDB.proximity("sleek", "white").within(1, "shoes")).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ (pdb.prox_array('sleek', 'white') ## 1 ## 'shoes'))), sql
  end
  it "near with regex wrapper" do
    sql = MockItem.search(:description).near(ParadeDB.regex_term("sl.*").within(1, "shoes")).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ (pdb.prox_regex('sl.*') ## 1 ## 'shoes'))), sql
  end
  it "near with mixed array left operand" do
    sql = MockItem.search(:description).near(ParadeDB.proximity(ParadeDB.regex_term("sl.*"), "white").within(1, "shoes")).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ (pdb.prox_array(pdb.prox_regex('sl.*'), 'white') ## 1 ## 'shoes'))), sql
  end
  it "near with array right operand" do
    sql = MockItem.search(:description).near(ParadeDB.proximity("sleek").within(1, "white", "shoes")).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ ('sleek' ## 1 ## pdb.prox_array('white', 'shoes')))), sql
  end
  it "near left-associated chained proximity" do
    sql = MockItem.search(:description).near(ParadeDB.proximity("trail").within(1, "running").within(1, "shoes")).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ (('trail' ## 1 ## 'running') ## 1 ## 'shoes'))), sql
  end
  it "near right-nested chained proximity" do
    sql = MockItem.search(:description).near(ParadeDB.proximity("trail").within(1, ParadeDB.proximity("running").within(1, "shoes"))).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ ('trail' ## 1 ## ('running' ## 1 ## 'shoes')))), sql
  end
  it "near boosted proximity" do
    sql = MockItem.search(:description).near(ParadeDB.boost(ParadeDB.proximity("sleek").within(1, "shoes"), 2.0)).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ ('sleek' ## 1 ## 'shoes')::pdb.boost(2.0))), sql
  end
  it "near constant score proximity" do
    sql = MockItem.search(:description).near(ParadeDB.constant(ParadeDB.proximity("sleek").within(1, "shoes"), 1.0)).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ ('sleek' ## 1 ## 'shoes')::pdb.const(1.0))), sql
  end
  it "supports composed constant score modifiers" do
    {
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ||| 'running shoes'::pdb.whitespace::pdb.const(1.0))) => MockItem.search(:description).match_any(ParadeDB.constant(ParadeDB.tokenize("running shoes", ParadeDB::Tokenizer.whitespace()), 1.0)),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" === 'shose'::pdb.fuzzy(2)::pdb.query::pdb.const(1.0))) => MockItem.search(:description).term(ParadeDB.constant(ParadeDB.fuzzy("shose", 2), 1.0)),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### 'running shoes'::pdb.slop(2)::pdb.query::pdb.const(1.0))) => MockItem.search(:description).phrase(ParadeDB.constant(ParadeDB.slop("running shoes", 2), 1.0))
    }.each do |expected, relation|
      assert_query_sql expected, relation.to_sql
    end
  end
  it "phrase prefix" do
    sql = MockItem.search(:description).phrase_prefix("run", "sh").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.phrase_prefix(ARRAY['run', 'sh']))), sql
  end
  it "phrase prefix with max expansion" do
    sql = MockItem.search(:description).phrase_prefix("run", "sh", max_expansion: 100).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.phrase_prefix(ARRAY['run', 'sh'], 100))), sql
  end
  it "parse query" do
    sql = MockItem.search(:description).parse("running AND shoes", lenient: true).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.parse('running AND shoes', lenient => true))), sql
  end
  it "parse query with conjunction mode" do
    sql = MockItem.search(:description).parse("running shoes", conjunction_mode: true).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.parse('running shoes', conjunction_mode => true))), sql
  end
  it "parse query without options" do
    sql = MockItem.search(:description).parse("running AND shoes").to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.parse('running AND shoes'))), sql
  end
  it "parse query with lenient false" do
    sql = MockItem.search(:description).parse("running AND shoes", lenient: false).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.parse('running AND shoes', lenient => false))), sql
  end
  it "match all wrapper" do
    sql = MockItem.search(:id).match_all.to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."id" @@@ pdb.all())), sql
  end
  it "exists wrapper" do
    sql = MockItem.search(:id).exists.to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."id" @@@ pdb.exists())), sql
  end
  it "range term relation" do
    %w[Intersects Contains Within].each do |relation|
      sql = MockItem.search(:weight_range).range_term("(10, 12]", relation: relation, range_type: "int4range").to_sql
      assert_query_sql %Q{SELECT mock_items.* FROM mock_items WHERE ("mock_items"."weight_range" @@@ pdb.range_term('(10, 12]'::int4range, '#{relation}'))}, sql
    end
  end
  it "range term scalar value" do
    sql = MockItem.search(:weight_range).range_term(1).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."weight_range" @@@ pdb.range_term(1))), sql
  end
  it "more like this" do
    sql = MockItem.more_like_this(3, fields: [:description]).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."id" @@@ pdb.more_like_this(3, ARRAY['description']))), sql
  end
  it "more like this with json string" do
    sql = MockItem.more_like_this('{"description": "running shoes"}').to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."id" @@@ pdb.more_like_this('{"description": "running shoes"}'))), sql
  end
  it "more like this with json hash" do
    json_doc = { description: "running shoes", category: "footwear" }.to_json
    sql = MockItem.more_like_this(json_doc).to_sql
    assert_query_sql %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."id" @@@ pdb.more_like_this('{"description":"running shoes","category":"footwear"}'))), sql
  end
  it "more like this with advanced options" do
    sql = MockItem.more_like_this(
      5,
      fields: [:description],
      min_term_freq: 2,
      max_query_terms: 10,
      min_doc_freq: 1,
      max_doc_freq: 200,
      min_word_length: 3,
      max_word_length: 15,
      stopwords: %w[the a]
    ).to_sql

    expected = %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."id" @@@ pdb.more_like_this(5, ARRAY['description'], min_term_frequency => 2, max_query_terms => 10, min_doc_frequency => 1, max_doc_frequency => 200, min_word_length => 3, max_word_length => 15, stopwords => ARRAY['the', 'a'])))
    assert_query_sql expected, sql
  end
  it "more like this key extraction does not fallback to id for non-id key fields" do
    relation = MockItem.all.extending(ParadeDB::SearchMethods)
    key = Struct.new(:id).new(42)

    error = assert_raises(ArgumentError) { relation.send(:more_like_this_key_value, key, :external_id) }
    assert_includes error.message, "external_id"
    assert_equal 42, relation.send(:more_like_this_key_value, key, :id)
  end
  it "with score and order" do
    sql = MockItem.search(:description)
                 .match_all("running shoes")
                 .with_score
                 .order(search_score: :desc)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.score("mock_items") AS search_score FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes')
      ORDER BY search_score DESC
    SQL

    assert_query_sql expected, sql
  end
  it "with snippet default" do
    sql = MockItem.search(:description)
                 .match_all("running shoes")
                 .with_snippet(:description)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.snippet("mock_items"."description") AS description_snippet FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes')
    SQL

    assert_query_sql expected, sql
  end
  it "applies snippet options independently" do
    matches = MockItem.search(:description).match_all("shoes")
    expect(matches.with_snippet(:description, max_chars: 30).first.description_snippet).not_to be_empty
    expect(matches.with_snippet(:description, end_tag: "</mark>").first.description_snippet.downcase).to include("<b>shoes</mark>")
  end

  it "with snippet custom" do
    sql = MockItem.search(:description)
                 .match_all("running shoes")
                 .with_snippet(:description, start_tag: '<mark>', end_tag: '</mark>', max_chars: 100)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.snippet("mock_items"."description", start_tag => '<mark>', end_tag => '</mark>', max_num_chars => 100) AS description_snippet FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes')
    SQL

    assert_query_sql expected, sql
  end
  it "with snippets custom options" do
    sql = MockItem.search(:description)
                 .match_all("running shoes")
                 .with_snippets(:description, max_chars: 15, limit: 1, offset: 0, sort_by: :position)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.snippets("mock_items"."description", max_num_chars => 15, "limit" => 1, "offset" => 0, sort_by => 'position') AS description_snippets FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes')
    SQL

    assert_query_sql expected, sql
  end
  it "with snippet positions" do
    sql = MockItem.search(:description)
                 .match_all("running shoes")
                 .with_snippet_positions(:description)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.snippet_positions("mock_items"."description") AS description_snippet_positions FROM mock_items
      WHERE ("mock_items"."description" &&& 'running shoes')
    SQL

    assert_query_sql expected, sql
  end
  it "with score then with snippet keeps both projections" do
    sql = MockItem.search(:description)
                 .match_all("shoes")
                 .with_score
                 .with_snippet(:description)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.score("mock_items") AS search_score, pdb.snippet("mock_items"."description") AS description_snippet FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes')
    SQL

    assert_query_sql expected, sql
  end
  it "with score explanation selects pdb.explain_score of the key" do
    sql = MockItem.search(:description).match_all("shoes").with_score.with_score_explanation.to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.score("mock_items") AS search_score, pdb.explain_score("mock_items") AS search_score_explanation FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes')
    SQL

    # Only the SQL is compared, because a server without `pdb.explain_score` can't run it.
    assert_sql_equal expected, sql
  end
  it "with snippet then with score keeps both projections" do
    sql = MockItem.search(:description)
                 .match_all("shoes")
                 .with_snippet(:description)
                 .with_score
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.snippet("mock_items"."description") AS description_snippet, pdb.score("mock_items") AS search_score FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes')
    SQL

    assert_query_sql expected, sql
  end
  it "with snippets custom alias" do
    sql = MockItem.search(:description).match_all("shoes")
                     .with_snippets(:description, as: :all_snips)
                     .to_sql

    assert_query_sql %(SELECT mock_items.*, pdb.snippets("mock_items"."description") AS all_snips FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes')), sql
  end
  it "with snippet positions custom alias" do
    sql = MockItem.search(:description).match_all("shoes")
                     .with_snippet_positions(:description, as: "positions")
                     .to_sql

    assert_query_sql %(SELECT mock_items.*, pdb.snippet_positions("mock_items"."description") AS positions FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes')), sql
  end
  it "facets only" do
    facet_sql = MockItem.search(:description).match_all("shoes")
                       .build_facet_query(fields: [:category, :rating], size: 10, order: :count_desc)
                       .sql

    expected = %(SELECT pdb.agg('{"terms":{"field":"category","size":10,"order":{"_count":"desc"}}}') AS category_facet, pdb.agg('{"terms":{"field":"rating","size":10,"order":{"_count":"desc"}}}') AS rating_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes')) paradedb_facet_source)

    assert_query_sql expected, facet_sql
  end
  it "with facets rows plus facets" do
    sql = MockItem.search(:description).match_all("shoes")
                 .where(in_stock: true)
                 .with_facets(:category, :rating, size: 10)
                 .order(rating: :desc)
                 .limit(10)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.agg('{"terms":{"field":"category","size":10,"order":{"_count":"desc"}}}') OVER () AS _category_facet, pdb.agg('{"terms":{"field":"rating","size":10,"order":{"_count":"desc"}}}') OVER () AS _rating_facet FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes') AND "mock_items"."in_stock" = true
      ORDER BY "mock_items"."rating" DESC
      LIMIT 10
    SQL

    assert_query_sql expected, sql
  end
  it "facets with custom agg without fields still projects aggregate" do
    [{ "value_count" => { "field" => "id" } }, '{"value_count":{"field":"id"}}'].each do |agg|
      facet_sql = MockItem.search(:description).match_all("shoes")
                             .build_facet_query(fields: [], size: 99, order: :count_asc, missing: "(missing)", agg: agg)
                             .sql

      assert_query_sql %(SELECT pdb.agg('{"value_count":{"field":"id"}}') AS agg_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes')) paradedb_facet_source), facet_sql
    end
  end
  it "facets without paradedb predicates" do
    facet_sql = MockItem.where(in_stock: true)
                           .extending(ParadeDB::SearchMethods)
                           .build_facet_query(fields: [:category], size: 10, order: nil)
                           .sql

    expected = %(SELECT pdb.agg('{\"terms\":{\"field\":\"category\",\"size\":10}}') AS category_facet FROM (SELECT mock_items.* FROM mock_items WHERE \"mock_items\".\"in_stock\" = TRUE AND (\"mock_items\" @@@ pdb.all())) paradedb_facet_source)

    assert_query_sql expected, facet_sql
  end
  it "facets with size nil omits size clause" do
    facet_sql = MockItem.search(:description).match_all("shoes")
                           .build_facet_query(fields: [:category], size: nil, order: nil)
                           .sql

    expected = %(SELECT pdb.agg('{"terms":{"field":"category"}}') AS category_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes')) paradedb_facet_source)
    assert_query_sql expected, facet_sql
  end
  it "facets with raw paradedb sql predicate does not append match all" do
    facet_sql = MockItem.where(Arel.sql(%("mock_items"."description" @@@ pdb.regex('run.*'))))
                           .extending(ParadeDB::SearchMethods)
                           .build_facet_query(fields: [:category], size: 10, order: nil)
                           .sql

    assert_query_sql %(SELECT pdb.agg('{"terms":{"field":"category","size":10}}') AS category_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.regex('run.*'))) paradedb_facet_source), facet_sql
  end
  it "facets with non paradedb sql predicate appends match all" do
    facet_sql = MockItem.where(Arel.sql(%("mock_items"."rating" > 3)))
                           .extending(ParadeDB::SearchMethods)
                           .build_facet_query(fields: [:category], size: 10, order: nil)
                           .sql

    assert_query_sql %(SELECT pdb.agg('{"terms":{"field":"category","size":10}}') AS category_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."rating" > 3) AND ("mock_items" @@@ pdb.all())) paradedb_facet_source), facet_sql
  end
  it "facets with mixed paradedb and standard predicates keeps existing paradedb predicate" do
    facet_sql = MockItem.where(in_stock: true)
                           .search(:description)
                           .match_all("shoes")
                           .build_facet_query(fields: [:category], size: 10, order: nil)
                           .sql

    assert_query_sql %(SELECT pdb.agg('{"terms":{"field":"category","size":10}}') AS category_facet FROM (SELECT mock_items.* FROM mock_items WHERE "mock_items"."in_stock" = TRUE AND ("mock_items"."description" &&& 'shoes')) paradedb_facet_source), facet_sql
  end
  it "with facets without paradedb predicates" do
    sql = MockItem.where(in_stock: true)
                     .extending(ParadeDB::SearchMethods)
                     .with_facets(:category, size: 10)
                     .order(:id)
                     .limit(10)
                     .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.*, pdb.agg('{"terms":{"field":"category","size":10,"order":{"_count":"desc"}}}') OVER () AS _category_facet FROM mock_items
      WHERE "mock_items"."in_stock" = TRUE AND ("mock_items" @@@ pdb.all())
      ORDER BY "mock_items"."id" ASC
      LIMIT 10
    SQL

    assert_query_sql expected, sql
  end
  it "with facets default order is desc count" do
    sql = MockItem.search(:description)
                     .match_all("shoes")
                     .with_facets(:category, size: 10)
                     .order(:id)
                     .limit(10)
                     .to_sql

    expected = %(SELECT mock_items.*, pdb.agg('{"terms":{"field":"category","size":10,"order":{"_count":"desc"}}}') OVER () AS _category_facet FROM mock_items WHERE ("mock_items"."description" &&& 'shoes') ORDER BY "mock_items"."id" ASC LIMIT 10)
    assert_query_sql expected, sql
  end
  it "with facets exact false emits second agg argument" do
    sql = MockItem.search(:description)
                     .match_all("shoes")
                     .with_facets(:category, size: 10, exact: false)
                     .order(:id)
                     .limit(10)
                     .to_sql

    expected = %(SELECT mock_items.*, pdb.agg('{"terms":{"field":"category","size":10,"order":{"_count":"desc"}}}', false) OVER () AS _category_facet FROM mock_items WHERE ("mock_items"."description" &&& 'shoes') ORDER BY "mock_items"."id" ASC LIMIT 10)
    assert_query_sql expected, sql
  end
  it "facets exact false raises" do
    error = assert_raises(ArgumentError) do
      MockItem.search(:description).match_all("shoes").facets(:category, exact: false)
    end
    assert_includes error.message, "facets(exact: false)"
  end
  it "with facets uses custom agg and ignores field size order missing" do
    sql = MockItem.search(:description)
                     .match_all("shoes")
                     .with_facets(
                       :category,
                       size: 20,
                       order: :count_desc,
                       missing: "(missing)",
                       agg: { "value_count" => { "field" => "id" } }
                     )
                     .order(:id)
                     .limit(10)
                     .to_sql

    assert_query_sql %(SELECT mock_items.*, pdb.agg('{"value_count":{"field":"id"}}') OVER () AS _agg_facet FROM mock_items WHERE ("mock_items"."description" &&& 'shoes') ORDER BY "mock_items"."id" ASC LIMIT 10), sql
  end
  it "facets_agg builds one pdb.agg projection per named aggregation" do
    facet_sql = MockItem.search(:description)
                           .match_all("shoes")
                           .send(
                             :build_aggregation_query,
                             MockItem.search(:description)
                                        .match_all("shoes")
                                        .send(
                                          :normalize_named_aggregation_specs,
                                          docs: ParadeDB::Aggregations.value_count(:id),
                                          avg_rating: ParadeDB::Aggregations.avg(:rating)
                                        ),
                             visibility: "transaction"
                           )
                           .sql

    assert_query_sql %(SELECT pdb.agg('{"value_count":{"field":"id"}}', 'transaction') AS docs_facet, pdb.agg('{"avg":{"field":"rating"}}', 'transaction') AS avg_rating_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes')) paradedb_agg_source), facet_sql
  end
  it "with_agg adds multiple window aggregates" do
    sql = MockItem.search(:description)
                     .match_all("shoes")
                     .with_agg(
                       visibility: "threshold",
                       docs: ParadeDB::Aggregations.value_count(:id),
                       avg_rating: ParadeDB::Aggregations.avg(:rating)
                     )
                     .order(:id)
                     .limit(10)
                     .to_sql

    assert_query_sql %(SELECT mock_items.*, pdb.agg('{"value_count":{"field":"id"}}', 'threshold') OVER () AS _docs_facet, pdb.agg('{"avg":{"field":"rating"}}', 'threshold') OVER () AS _avg_rating_facet FROM mock_items WHERE ("mock_items"."description" &&& 'shoes') ORDER BY "mock_items"."id" ASC LIMIT 10), sql
  end
  it "with_agg exact false emits second agg argument" do
    sql = MockItem.search(:description)
                     .match_all("shoes")
                     .with_agg(
                       exact: false,
                       docs: ParadeDB::Aggregations.value_count(:id)
                     )
                     .order(:id)
                     .limit(10)
                     .to_sql

    assert_query_sql %(SELECT mock_items.*, pdb.agg('{"value_count":{"field":"id"}}', false) OVER () AS _docs_facet FROM mock_items WHERE ("mock_items"."description" &&& 'shoes') ORDER BY "mock_items"."id" ASC LIMIT 10), sql
  end
  it "with_agg supports filtered named aggregations" do
    sql = MockItem.with_agg(
      electronics_count: ParadeDB::Aggregations.filtered(
        ParadeDB::Aggregations.value_count(:id),
        field: :category,
        term: "electronics"
      )
    ).order(:id).limit(10).to_sql

    assert_sql_equal %(SELECT mock_items.*, pdb.agg('{"value_count":{"field":"id"}}') FILTER (WHERE "mock_items"."category" === 'electronics') OVER () AS _electronics_count_facet FROM mock_items WHERE ("mock_items" @@@ pdb.all()) ORDER BY "mock_items"."id" ASC LIMIT 10), sql
  end
  it "facets_agg supports filtered named aggregations" do
    facet_sql = MockItem.search(:description)
                           .match_all("shoes")
                           .send(
                             :build_aggregation_query,
                             MockItem.search(:description)
                                        .match_all("shoes")
                                        .send(
                                          :normalize_named_aggregation_specs,
                                          electronics_count: ParadeDB::Aggregations.filtered(
                                            ParadeDB::Aggregations.value_count(:id),
                                            field: :category,
                                            term: "electronics"
                                          )
                                        )
                           )
                           .sql

    assert_query_sql %(SELECT pdb.agg('{"value_count":{"field":"id"}}') FILTER (WHERE "paradedb_agg_source"."category" === 'electronics') AS electronics_count_facet FROM (SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& 'shoes')) paradedb_agg_source), facet_sql
  end
  it "model with_agg class helper delegates to relation api" do
    sql = MockItem.with_agg(docs: ParadeDB::Aggregations.value_count(:id)).order(:id).limit(10).to_sql

    assert_query_sql %(SELECT mock_items.*, pdb.agg('{"value_count":{"field":"id"}}') OVER () AS _docs_facet FROM mock_items WHERE ("mock_items" @@@ pdb.all()) ORDER BY "mock_items"."id" ASC LIMIT 10), sql
  end
  it "aggregate_by builds grouped aggregation query" do
    sql = MockItem.search(:category)
                     .term("electronics")
                     .aggregate_by(
                       :rating,
                       agg: ParadeDB::Aggregations.value_count(:id)
                     )
                     .order(:rating)
                     .limit(5)
                     .to_sql

    expected = <<~SQL.strip
      SELECT "mock_items"."rating", pdb.agg('{"value_count":{"field":"id"}}') AS agg FROM "mock_items"
      WHERE ("mock_items"."category" === 'electronics')
      GROUP BY "mock_items"."rating"
      ORDER BY "mock_items"."rating" ASC
      LIMIT 5
    SQL

    assert_query_sql expected, sql
  end
  it "combines facets across groups" do
    scope = MockItem.search(:id)
    builder = scope.builder
    total = builder.combine_agg(builder.agg('{"value_count":{"field":"id"}}')).over.as("total")
    query = scope.where(builder.match_all(:id))
                    .select(:in_stock, Arel.sql("COUNT(*) AS group_rows"), total)
                    .group(:in_stock)
                    .order(:in_stock)

    expected = <<~SQL.strip
      SELECT "mock_items"."in_stock", COUNT(*) AS group_rows, pdb.combine_agg(pdb.agg('{"value_count":{"field":"id"}}')) OVER () AS total
      FROM "mock_items" WHERE "mock_items"."id" @@@ pdb.all()
      GROUP BY "mock_items"."in_stock" ORDER BY "mock_items"."in_stock" ASC
    SQL
    assert_query_sql expected, query.to_sql
    rows = query.to_a
    expect(rows.map { |row| row["in_stock"] }).to match_array(MockItem.distinct.pluck(:in_stock))
    count = rows.sum { |row| row["group_rows"] }
    expect(rows.map { |row| JSON.parse(row.read_attribute_before_type_cast("total")) }).to all(eq({"value" => count}))
  end
  it "aggregate_by can group without selecting the group fields" do
    query = MockItem.aggregate_by(
      :rating,
      select_group_fields: false,
      agg: ParadeDB::Aggregations.top_hits(size: 3, sort: [{ id: "asc" }], docvalue_fields: ["id"])
    )

    expected = <<~SQL.strip
      SELECT pdb.agg('{"top_hits":{"size":3,"sort":[{"id":"asc"}],"docvalue_fields":["id"]}}') AS agg FROM "mock_items"
      WHERE ("mock_items" @@@ pdb.all())
      GROUP BY "mock_items"."rating"
    SQL

    assert_query_sql expected, query.to_sql
  end

  it "model aggregate_by adds match all when no paradedb predicate exists" do
    sql = MockItem.aggregate_by(:rating, agg: ParadeDB::Aggregations.value_count(:id)).to_sql

    assert_query_sql %(SELECT "mock_items"."rating", pdb.agg('{"value_count":{"field":"id"}}') AS agg FROM "mock_items" WHERE ("mock_items" @@@ pdb.all()) GROUP BY "mock_items"."rating"), sql
  end
  it "with facets load requires order and limit" do
    rel = MockItem.search(:description)
                     .match_all("shoes")
                     .with_facets(:category, size: 10)

    error = assert_raises(ParadeDB::FacetQueryError) { rel.load }
    assert_includes error.message, "ORDER BY and LIMIT"
  end
  it "with facets load requires limit" do
    rel = MockItem.search(:description)
                     .match_all("shoes")
                     .with_facets(:category, size: 10)
                     .order(:id)

    error = assert_raises(ParadeDB::FacetQueryError) { rel.load }
    assert_includes error.message, "LIMIT"
  end
  it "with facets load requires order" do
    rel = MockItem.search(:description)
                     .match_all("shoes")
                     .with_facets(:category, size: 10)
                     .limit(10)

    error = assert_raises(ParadeDB::FacetQueryError) { rel.load }
    assert_includes error.message, "ORDER BY"
  end

  it "searches and ranks a table without a primary key" do
    connection = ActiveRecord::Base.connection
    connection.execute("CREATE TEMP TABLE keyless_docs (code int, body text, embedding pdb.vector(3))")
    connection.execute("INSERT INTO keyless_docs VALUES (1, 'running shoes', '[1,0,0]'), (2, 'boots', '[0,1,0]')")
    connection.execute("CREATE INDEX ON keyless_docs USING paradedb (code, body, embedding)")
    model = Class.new(ActiveRecord::Base) do
      include ParadeDB::Model
      self.table_name = "keyless_docs"
      self.primary_key = nil
    end

    result = model.search(:body).match_all("running").with_score.to_a
    assert_equal 1, result.size
    expect(result[0].search_score).to be_positive
    assert_equal [1], model.nearest(:embedding, [1, 0, 0]).limit(1).pluck(:code)
    expect(model.more_like_this(1, lookup: :code).to_sql).to include('"keyless_docs"."code" @@@')
  ensure
    connection.execute("DROP TABLE IF EXISTS pg_temp.keyless_docs")
  end

  it "nearest orders by distance without a match-all predicate" do
    sql = MockItem.nearest(:embedding, [1, 2, 3, 4, 5, 6, 7, 8]).limit(2).to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      ORDER BY "mock_items"."embedding" <-> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector ASC
      LIMIT 2
    SQL

    assert_query_sql expected, sql
  end
  it "nearest respects an explicit metric" do
    sql = MockItem.nearest(:embedding, [1, 2, 3, 4, 5, 6, 7, 8], metric: :ip).limit(2).to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      ORDER BY "mock_items"."embedding" <#> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector ASC
      LIMIT 2
    SQL

    assert_query_sql expected, sql
  end
  it "nearest defaults the metric from the index definition" do
    sql = VectorIndexedMockItem.nearest(:embedding, [1, 2, 3, 4, 5, 6, 7, 8]).limit(2).to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      ORDER BY "mock_items"."embedding" <=> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector ASC
      LIMIT 2
    SQL

    assert_query_sql expected, sql
  end
  it "nearest preserves existing paradedb predicates" do
    sql = MockItem.search(:description)
                 .match_all("shoes")
                 .nearest(:embedding, [1, 2, 3, 4, 5, 6, 7, 8], metric: :l2)
                 .limit(2)
                 .to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      WHERE ("mock_items"."description" &&& 'shoes')
      ORDER BY "mock_items"."embedding" <-> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector ASC
      LIMIT 2
    SQL

    assert_query_sql expected, sql
  end
  it "nearest chains with standard relation filters" do
    sql = MockItem.where(in_stock: true).extending(ParadeDB::SearchMethods)
                 .nearest(:embedding, [1, 2, 3, 4, 5, 6, 7, 8]).limit(5).to_sql

    expected = <<~SQL.strip
      SELECT mock_items.* FROM mock_items
      WHERE "mock_items"."in_stock" = true
      ORDER BY "mock_items"."embedding" <-> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector ASC
      LIMIT 5
    SQL

    assert_query_sql expected, sql
  end
  it "builds metric-specific vector distance expressions" do
    assert_query_sql %(SELECT "mock_items"."embedding" <-> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector AS distance FROM "mock_items"), MockItem.select(MockItem.l2_distance(:embedding, [1, 2, 3, 4, 5, 6, 7, 8]).as("distance")).to_sql
    assert_query_sql %(SELECT "mock_items"."embedding" <=> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector AS distance FROM "mock_items"), MockItem.select(MockItem.cosine_distance(:embedding, [1, 2, 3, 4, 5, 6, 7, 8]).as("distance")).to_sql
    assert_query_sql %(SELECT "mock_items"."embedding" <#> '[1.0,2.0,3.0,4.0,5.0,6.0,7.0,8.0]'::pdb.vector AS distance FROM "mock_items"), MockItem.select(MockItem.inner_product(:embedding, [1, 2, 3, 4, 5, 6, 7, 8]).as("distance")).to_sql
  end
end


RSpec.describe "Aggregations" do
  it "builds named payload with helper specs" do
    payload = ParadeDB::Aggregations.build_named_payload(
      docs: ParadeDB::Aggregations.value_count(:id),
      avg_rating: ParadeDB::Aggregations.avg(:rating),
      by_rating: ParadeDB::Aggregations.range(:rating, ranges: [{ to: 3 }, { from: 3, to: 6 }])
    )

    assert_equal ["docs", "avg_rating", "by_rating"], payload.keys
    assert_equal({ "value_count" => { "field" => "id" } }, payload["docs"])
    assert_equal({ "avg" => { "field" => "rating" } }, payload["avg_rating"])
    assert_includes payload["by_rating"], "range"
  end

  it "supports histogram and date_histogram helpers" do
    histogram = ParadeDB::Aggregations.histogram(:rating, interval: 1)
    date_histogram = ParadeDB::Aggregations.date_histogram(:created_at, fixed_interval: "30d")

    assert_equal({ "histogram" => { "field" => "rating", "interval" => 1 } }, histogram)
    assert_equal({ "date_histogram" => { "field" => "created_at", "fixed_interval" => "30d" } }, date_histogram)
  end

  it "supports top_hits helper" do
    top_hits = ParadeDB::Aggregations.top_hits(
      size: 3,
      from: 1,
      sort: [{ created_at: :desc }, { id: "asc" }],
      docvalue_fields: %i[id created_at]
    )

    assert_equal(
      {
        "top_hits" => {
          "size" => 3,
          "from" => 1,
          "sort" => [{ "created_at" => "desc" }, { "id" => "asc" }],
          "docvalue_fields" => %w[id created_at]
        }
      },
      top_hits
    )
  end

  it "supports filtered helper with field and term" do
    filtered = ParadeDB::Aggregations.filtered(
      ParadeDB::Aggregations.value_count(:id),
      field: :category,
      term: "electronics"
    )

    assert_kind_of ParadeDB::Aggregations::FilteredSpec, filtered
    assert_equal({ "value_count" => { "field" => "id" } }, filtered.spec)
    assert_equal "category", filtered.filter.field
    assert_equal "electronics", filtered.filter.term
  end

  it "rejects empty named payload" do
    error = assert_raises(ArgumentError) { ParadeDB::Aggregations.build_named_payload({}) }
    assert_includes error.message, "at least one named aggregation"
  end

  it "rejects specs with multiple top-level keys" do
    error = assert_raises(ArgumentError) do
      ParadeDB::Aggregations.build_named_payload(
        broken: { "value_count" => { "field" => "id" }, "avg" => { "field" => "rating" } }
      )
    end
    assert_includes error.message, "exactly one top-level key"
  end

  it "rejects filtered helper without filter inputs" do
    error = assert_raises(ArgumentError) do
      ParadeDB::Aggregations.filtered(ParadeDB::Aggregations.value_count(:id))
    end

    assert_includes error.message, "requires filter: or both field: and term:"
  end
end


class GuardTestProduct < ActiveRecord::Base
  include ParadeDB::Model
  self.table_name = :mock_items
end

RSpec.describe "Guards" do
  let(:relation) { GuardTestProduct.all.extending(ParadeDB::SearchMethods) }
  let(:builder) { GuardTestProduct.search(:description).send(:builder) }

  it "requires a search field for query methods" do
    [
      -> { relation.match_all("shoes") },
      -> { relation.match_any("shoes") },
      -> { relation.excluding("shoes") },
      -> { relation.phrase("running shoes") },
      -> { relation.regex("run.*") },
      -> { relation.regex_phrase("run.*", "sho.*") },
      -> { relation.term("shoes") },
      -> { relation.term_set("shoes") },
      -> { relation.near(ParadeDB.proximity("running").within(1, "shoes")) },
      -> { relation.phrase_prefix("run") },
      -> { relation.parse("running AND shoes") },
      -> { relation.match_all },
      -> { relation.exists },
      -> { relation.range_term(1) }
    ].each do |call|
      assert_includes assert_raises(ArgumentError, &call).message, "No search field set"
    end
  end

  it "validates query modifiers" do
    [
      [-> { ParadeDB.boost("shoes", "high") }, "factor must be numeric"],
      [-> { ParadeDB.tokenize("shoes", "whitespace") }, "tokenizer must be a Tokenizer"],
      [-> { ParadeDB.slop("running shoes", "lots") }, "distance must be numeric"],
      [-> { ParadeDB.fuzzy("shoes", "far") }, "distance must be numeric"],
      [-> { ParadeDB.fuzzy("shoes", 5) }, "distance must be between 0 and 2"],
      [-> { ParadeDB.constant("shoes", "fixed") }, "score must be numeric"],
      [-> { ParadeDB.expand(" ", ShopSynonym, :rule) }, "expand requires non-empty search text"],
      [-> { ParadeDB.expand("sofa", "shop_synonyms", :rule) }, "expand requires a model class or relation"],
      [-> { ParadeDB.expand("sofa", ShopSynonym, nil) }, "expand requires a rule column name"],
      [-> { ParadeDB.expand("sofa", ShopSynonym.limit(5).distinct, :rule) }, "expand does not take rules with limit, distinct"],
      [-> { ParadeDB.regex_term("sl.*", max_expansions: "100") }, "max_expansions must be an integer"],
      [-> { builder.near(:description, "running") }, "near requires a ParadeDB.proximity"],
      [-> { builder.near(:description, ParadeDB.proximity("running")) }, "near requires at least one within clause"],
      [-> { builder.range_term(:weight_range, "(10, 12]", relation: "Intersects") }, "relation requires range_type"],
      [-> { builder.range_term(:weight_range, "(10, 12]", relation: "Overlap", range_type: "int4range") }, "Unknown range relation"],
      [-> { builder.phrase_prefix(:description, "run", max_expansion: "100") }, "max_expansion must be an integer"]
    ].each do |call, message|
      assert_includes assert_raises(ArgumentError, &call).message, message
    end
  end

  it "rejects empty query arguments" do
    [
      [-> { builder.match(:description) }, "at least one search term"],
      [-> { builder.match(:description, "   ") }, "at least one search term"],
      [-> { builder.match_any(:description) }, "at least one search term"],
      [-> { builder.term_set(:description) }, "term_set requires at least one value"],
      [-> { builder.phrase_prefix(:description) }, "phrase_prefix requires at least one term"],
      [-> { builder.phrase(:description, []) }, "phrase array input requires at least one term"],
      [-> { builder.regex_phrase(:description) }, "regex_phrase requires at least one pattern"]
    ].each do |call, message|
      assert_includes assert_raises(ArgumentError, &call).message, message
    end
  end

  it "validates projection options" do
    [
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippet(:description, max_chars: "abc") }, /invalid value/i],
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippets(:description, max_chars: "abc") }, /max_chars must be an integer/],
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippets(:description, limit: "abc") }, /limit must be an integer/],
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippets(:description, offset: "abc") }, /offset must be an integer/],
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippets(:description, sort_by: :unknown) }, /sort_by must be one of/],
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippets(:description, as: " ") }, /as cannot be blank/],
      [-> { GuardTestProduct.search(:description).match_all("shoes").with_snippet_positions(:description, as: "") }, /as cannot be blank/]
    ].each do |call, message|
      assert_match message, assert_raises(ArgumentError, &call).message
    end
  end

  it "validates more-like-this and facet options" do
    search = GuardTestProduct.search(:description).match_all("shoes")
    [
      [-> { GuardTestProduct.more_like_this(1, unsupported_option: 2) }, ArgumentError, "Unknown more_like_this option"],
      [-> { GuardTestProduct.more_like_this(1, min_term_freq: "2") }, ArgumentError, "min_term_frequency must be an Integer >= 1"],
      [-> { GuardTestProduct.more_like_this(1, min_term_freq: 0) }, ArgumentError, "min_term_frequency must be an Integer >= 1"],
      [-> { GuardTestProduct.more_like_this(1, stopwords: "the") }, ArgumentError, "stopwords must be an Array of strings"],
      [-> { GuardTestProduct.more_like_this(1, stopwords: ["the", 123]) }, ArgumentError, "stopwords must contain only strings"],
      [-> { search.build_facet_query(fields: []) }, ArgumentError, "facets requires at least one field or agg"],
      [-> { search.build_facet_query(fields: [:category, "category"]) }, ArgumentError, "Facet field names must be unique"],
      [-> { search.build_facet_query(fields: [123]) }, TypeError, "Facet field names must be strings or symbols"],
      [-> { search.build_facet_query(fields: [:category], size: -1) }, ArgumentError, "Facet size must be an integer"],
      [-> { search.build_facet_query(fields: [:category], order: "bogus") }, ArgumentError, "Unknown facet order"],
      [-> { search.with_facets(:category, agg: 123) }, ArgumentError, "agg must be a Hash or JSON String"],
      [-> { search.facets(:category, agg: Object.new) }, ArgumentError, "agg must be a Hash or JSON String"],
      [-> { search.with_agg }, ArgumentError, "at least one named aggregation"],
      [-> { search.with_agg(broken: { value_count: { field: "id" }, avg: { field: "rating" } }) }, ArgumentError, "exactly one top-level key"]
    ].each do |call, error_class, message|
      assert_includes assert_raises(error_class, &call).message, message
    end
  end

  it "requires order and limit before loading windowed facets" do
    base = GuardTestProduct.search(:description).match_all("shoes").with_facets(:category)

    [[base, "ORDER BY and LIMIT"], [base.order(:id), "LIMIT"], [base.limit(10), "ORDER BY"]].each do |query, message|
      assert_includes assert_raises(ParadeDB::FacetQueryError) { query.load }.message, message
    end
  end
end


RSpec.describe ParadeDB::Proximity::RegexTerm do
  it "builds a regex wrapper" do
    regex_term = ParadeDB.regex_term("sl.*", max_expansions: 100)

    assert_equal "sl.*", regex_term.pattern
    assert_equal 100, regex_term.max_expansions
  end

  it "rejects non-string patterns" do
    error = assert_raises(ArgumentError) { ParadeDB.regex_term(123) }

    assert_includes error.message, "pattern must be a String"
  end

  it "rejects non-integer max expansions" do
    error = assert_raises(ArgumentError) { ParadeDB.regex_term("sl.*", max_expansions: "100") }

    assert_includes error.message, "max_expansions must be an integer"
  end

  it "chains into a proximity clause" do
    clause = ParadeDB.regex_term("sl.*").within(1, "shoes")

    assert_instance_of ParadeDB::Proximity::Clause, clause
    assert_instance_of ParadeDB::Proximity::RegexTerm, clause.operand
    assert_equal 1, clause.clauses.first.distance
    assert_equal "shoes", clause.clauses.first.operand
  end
end

RSpec.describe ParadeDB::Proximity::Clause do
  it "builds from a single term" do
    clause = ParadeDB.proximity("running")

    assert_equal "running", clause.operand
    assert_empty clause.clauses
  end

  it "builds from multiple terms" do
    clause = ParadeDB.proximity("sleek", "white")

    assert_equal ["sleek", "white"], clause.operand
  end

  it "returns a new clause when chaining" do
    base = ParadeDB.proximity("running")
    chained = base.within(1, "shoes")

    assert_empty base.clauses
    assert_equal 1, chained.clauses.length
  end

  it "supports nested clauses" do
    nested = ParadeDB.proximity("right").within(3, "associative")
    clause = ParadeDB.proximity(ParadeDB.regex_term("sl.*"), "running").within(3, nested)

    assert_equal nested, clause.clauses.first.operand
  end

  it "rejects empty base operands" do
    error = assert_raises(ArgumentError) { ParadeDB.proximity([]) }

    assert_includes error.message, "proximity requires at least one term"
  end

  it "rejects empty within operands" do
    error = assert_raises(ArgumentError) { ParadeDB.proximity("running").within(1, []) }

    assert_includes error.message, "within requires at least one term"
  end
end


RSpec.describe "Query" do
  it "builds regex query json" do
    query = ParadeDB::Query.regex("key.*")

    assert_equal({ "regex" => { "pattern" => "key.*" } }, query)
  end

  it "rejects non-string regex pattern" do
    error = assert_raises(ArgumentError) { ParadeDB::Query.regex(123) }

    assert_includes error.message, "pattern must be a String"
  end
end


class StatementCacheProduct < ActiveRecord::Base
  include ParadeDB::Model
  self.table_name = :mock_items
end

RSpec.describe "StatementCache" do
  before(:context) do
    setup_test_index
  end
  it "arel node identity in ast" do
    # Verifies that ParadeDB query expressions allow relation ASTs to be compared for equality,
    # which is a prerequisite for effective ActiveRecord statement caching.
    rel1 = StatementCacheProduct.search(:description).match_all(ParadeDB.boost("shoes", 2.0))
    rel2 = StatementCacheProduct.search(:description).match_all(ParadeDB.boost("shoes", 2.0))
    rel3 = StatementCacheProduct.search(:description).match_all(ParadeDB.boost("shoes", 3.0))

    assert_equal rel1.arel.ast, rel2.arel.ast
    assert_equal rel1.arel.ast.hash, rel2.arel.ast.hash

    refute_equal rel1.arel.ast, rel3.arel.ast
    refute_equal rel1.arel.ast.hash, rel3.arel.ast.hash
  end
  it "statement cache execution" do
    # Verifies that a cached statement containing ParadeDB nodes can be executed.
    cache = ActiveRecord::StatementCache.create(StatementCacheProduct.connection) do
      StatementCacheProduct.search(:description).match_all(ParadeDB.boost("shoes", 2.0))
    end

    results = cache.execute([], StatementCacheProduct.connection)
    refute_nil results
  end
end


class ModelPrimaryKeyMockItemIndex < ParadeDB::Index
  self.table_name = :mock_items
  self.fields = {
    id: {},
    description: { tokenizer: ParadeDB::Tokenizer.simple() },
    category: {},
    rating: {}
  }
end

class ModelPrimaryKeyMockItem < ActiveRecord::Base
  include ParadeDB::Model
  self.table_name = :mock_items
  self.primary_key = :rating

  paradedb_index ModelPrimaryKeyMockItemIndex
end

RSpec.describe "ModelPrimaryKeyRuntime" do
  before do
    remove_test_indexes
    ActiveRecord::Base.connection.create_paradedb_index(ModelPrimaryKeyMockItemIndex)
  end

  after { remove_test_indexes }

  it "with_score uses the whole row" do
    sql = ModelPrimaryKeyMockItem.search(:description).match_all("wireless").with_score.order(search_score: :desc).limit(3).to_sql

    assert_query_sql <<~SQL, sql
      SELECT mock_items.*, pdb.score("mock_items") AS search_score FROM mock_items
      WHERE ("mock_items"."description" &&& 'wireless')
      ORDER BY search_score DESC
      LIMIT 3
    SQL
  end

  it "more_like_this uses the model primary key" do
    sql = ModelPrimaryKeyMockItem.more_like_this(1, fields: [:description]).order(:id).to_sql

    assert_query_sql <<~SQL, sql
      SELECT mock_items.* FROM mock_items
      WHERE ("mock_items"."rating" @@@ pdb.more_like_this(1, ARRAY['description']))
      ORDER BY "mock_items"."id" ASC
    SQL
  end

  it "with_facets uses the whole row for match all" do
    relation = ModelPrimaryKeyMockItem.where(category: "Electronics")
                                 .extending(ParadeDB::SearchMethods)
                                 .with_facets(agg: { "value_count" => { "field" => "id" } })
                                 .order(:id)
                                 .limit(10)

    assert_query_sql <<~SQL, relation.to_sql
      SELECT mock_items.*, pdb.agg('{"value_count":{"field":"id"}}') OVER () AS _agg_facet FROM mock_items
      WHERE "mock_items"."category" = 'Electronics' AND ("mock_items" @@@ pdb.all())
      ORDER BY "mock_items"."id" ASC
      LIMIT 10
    SQL
  end
end

RSpec.describe "Snippet-position pagination" do
  include_context "API parameter index"

  it "supports snippet-position pagination" do
    relation = ApiParameterItem.search(:description).match_any("shoes")
    rows = relation.with_snippet_positions(:description, limit: 1, offset: 1).order(:id).to_a
    expect(rows.length).to eq(2)
    native = ActiveRecord::Base.connection.select_rows("SELECT id, pdb.snippet_positions(description, \"limit\" => 1, \"offset\" => 1) FROM api_parameter_items WHERE description ||| 'shoes' ORDER BY id")
    expect(rows.map { |row| [row.id, row.description_snippet_positions] }).to eq(native)
  end
end

class ShopSynonym < ActiveRecord::Base
  self.table_name = :shop_synonyms
end

class Synonym < ActiveRecord::Base
  self.table_name = :synonyms
end

RSpec.describe "Synonym expansion" do
  before(:context) do
    setup_test_index
    ActiveRecord::Base.connection.execute(<<~SQL)
      CREATE TABLE shop_synonyms (rule pdb.synonym_rule NOT NULL);
      INSERT INTO shop_synonyms VALUES ('sofa, couch, divan'), ('sneakers => running shoes');
      CREATE INDEX shop_synonyms_idx ON shop_synonyms USING paradedb (rule);
      CREATE TABLE synonyms (set_name text NOT NULL, rule pdb.synonym_rule NOT NULL);
      INSERT INTO synonyms VALUES ('shop', 'sofa, couch'), ('colors', 'red, crimson');
      CREATE INDEX shop_idx ON synonyms USING paradedb (rule) WHERE set_name = 'shop';
    SQL
  end

  after(:context) { ActiveRecord::Base.connection.execute("DROP TABLE IF EXISTS shop_synonyms, synonyms") }

  it "inspects the tokens and alternatives produced by a synonym index" do
    rows = ParadeDB.paradedb_synonym_expansion("shop_synonyms_idx", "red sofa")

    assert_equal({ "position" => 0, "token" => "red", "alternatives" => ["red"] }, rows.first)
    assert_equal 1, rows[1]["position"]
    assert_equal "sofa", rows[1]["token"]
    assert_includes rows[1]["alternatives"], "couch"
  end

  it "passes the expand subquery to match and its modifiers" do
    rules = ParadeDB.expand("sofa", ShopSynonym, :rule)
    subquery = %((SELECT pdb.expand('sofa', "shop_synonyms"."rule") FROM "shop_synonyms"))
    {
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ||| #{subquery})) => MockItem.search(:description).match_any(rules),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" &&& #{subquery})) => MockItem.search(:description).match_all(rules),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ||| #{subquery}::pdb.fuzzy(1))) => MockItem.search(:description).match_any(ParadeDB.fuzzy(rules, 1)),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ||| #{subquery}::pdb.boost(2))) => MockItem.search(:description).match_any(ParadeDB.boost(rules, 2)),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### #{subquery})) => MockItem.search(:description).phrase(rules),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ### #{subquery}::pdb.slop(2))) => MockItem.search(:description).phrase(ParadeDB.slop(rules, 2)),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ #{subquery})) => MockItem.search(:description).parse(rules),
      %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ #{subquery}::pdb.fuzzy(1))) => MockItem.search(:description).parse(ParadeDB.fuzzy(rules, 1))
    }.each do |expected, relation|
      assert_sql_equal expected, relation.to_sql
    end
  end

  it "rejects parse options with an expansion" do
    rules = ParadeDB.expand("sofa", ShopSynonym, :rule)

    error = assert_raises(ArgumentError) { MockItem.search(:description).parse(rules, lenient: true) }
    assert_equal "parse options do not apply to an expansion", error.message
  end

  it "keeps pdb.parse and its options for another Arel node" do
    query = Arel::Nodes::NamedFunction.new("lower", [Arel::Nodes.build_quoted("SOFA")])
    sql = MockItem.search(:description).parse(query, conjunction_mode: true).to_sql

    expected = %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" @@@ pdb.parse(lower('SOFA'), conjunction_mode => TRUE)))
    assert_sql_equal expected, sql
  end

  it "writes the values of the set filter into the SQL with prepared statements" do
    connection = ActiveRecord::Base.connection
    assert connection.prepared_statements

    {
      %(WHERE "synonyms"."set_name" = 'shop') => Synonym.where(set_name: "shop"),
      %(WHERE "synonyms"."set_name" IN ('shop', 'colors')) => Synonym.select(:set_name).order(:set_name).where(set_name: %w[shop colors])
    }.each do |filter, rules|
      relation = MockItem.search(:description).match_any(ParadeDB.expand("sofa", rules, :rule))
      expected = %(SELECT mock_items.* FROM mock_items WHERE ("mock_items"."description" ||| (SELECT pdb.expand('sofa', "synonyms"."rule") FROM "synonyms" #{filter})))

      assert_sql_equal expected, connection.to_sql(relation.arel)
      assert_sql_equal expected, relation.to_sql
    end
  end

  describe "with a synonym index" do
    def explain(relation)
      ActiveRecord::Base.connection.select_values("EXPLAIN (COSTS OFF) #{relation.to_sql}").join("\n")
    end

    it "reads the rules from the index on the whole table" do
      relation = MockItem.search(:description).match_any(ParadeDB.expand("couch", ShopSynonym, :rule))

      assert_equal ["Classic leather sofa"], relation.pluck(:description)
      assert_includes explain(relation), "Synonyms: shop_synonyms_idx"
    end

    it "reads the rules from the partial index of the set filter" do
      relation = MockItem.search(:description).match_any(ParadeDB.expand("couch", Synonym.where(set_name: "shop"), :rule))

      assert_equal ["Classic leather sofa"], relation.pluck(:description)
      assert_includes explain(relation), "Synonyms: shop_idx"
    end

    it "expands a phrase and a parsed query" do
      phrase = MockItem.search(:description).phrase(ParadeDB.expand("leather couch", ShopSynonym, :rule))
      parse = MockItem.search(:description).parse(ParadeDB.expand("leather AND couch", ShopSynonym, :rule))

      [phrase, parse].each do |relation|
        assert_equal ["Classic leather sofa"], relation.pluck(:description)
        assert_includes explain(relation), "Synonyms: shop_synonyms_idx"
      end
    end

    it "keeps the typed words fuzzy" do
      relation = MockItem.search(:description).match_any(ParadeDB.fuzzy(ParadeDB.expand("shoe couch", ShopSynonym, :rule), 1))

      assert_equal ["Classic leather sofa", "Generic shoes", "Sleek running shoes", "White jogging shoes"], relation.pluck(:description).sort
      assert_includes explain(relation), "Synonyms: shop_synonyms_idx"
    end
  end
end

RSpec.describe "Score explanation" do
  before(:context) { setup_test_index }

  it "explains the score of a row" do
    row = MockItem.search(:description).match_any("shoes").with_score.with_score_explanation
                  .order(search_score: :desc, id: :asc).first

    assert_equal row.search_score, row.search_score_explanation["value"]
  end
end

RSpec.describe "Disjunction max and dynamic JSON" do
  it "casts the whole disjunction and validates the tie breaker" do
    builder = MockItem.search(:description).builder
    shoes = builder.match_any(:description, "shoes")
    footwear = builder.match_any(:category, "footwear")
    query = MockItem.where(ParadeDB.dismax(shoes, footwear, tie_breaker: 0.2))
    expect(query.to_sql).to include(" OR ", ")::pdb.dismax(0.2)")
    expect(query.to_a).not_to be_empty
    expect { ParadeDB.dismax(shoes, footwear, tie_breaker: 2) }.to raise_error(ArgumentError)
  end

  it "quotes dynamic JSON rules in order" do
    tokenizer = ParadeDB::Tokenizer.json_dynamic("match_key(it's)=literal", "fallback_tokenizer=simple")
    expect(tokenizer.render).to eq("pdb.json_dynamic('match_key(it''s)=literal','fallback_tokenizer=simple')")
  end
end
