# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Diagnostics" do
  before(:context) do
    setup_test_index
  end

  it "reports the quantized field and uses provided estimator samples" do
    conn = ActiveRecord::Base.connection
    conn.execute(<<~SQL)
      CREATE TEMP TABLE estimator_items (id integer PRIMARY KEY, embedding pdb.vector(64));
      INSERT INTO estimator_items
      SELECT i, (SELECT json_agg(sin(i * n))::text FROM generate_series(1,64) AS n)::pdb.vector
      FROM generate_series(1,1500) AS i;
      CREATE INDEX estimator_idx ON estimator_items USING paradedb (id, embedding pdb.vector_l2_ops)
      WITH (quantization='[1]');
    SQL
    config = ParadeDB::Diagnostics.vector_config("estimator_idx", "embedding").first
    segments = ParadeDB::Diagnostics.vector_info("estimator_idx", "embedding")
    expect(config["quantized"]).to be(true)
    expect(segments).not_to be_empty
    expect(segments).to all(include("vector_field" => "embedding", "quantized" => config["quantized"]))

    row = ParadeDB::Diagnostics.vector_estimator_info("estimator_idx", "embedding", queries: [Array.new(64, 1.0)]).first
    expect(row["query_source"]).to eq("provided")
    expect(row["query_count"]).to eq(1)
    expect(row["sample_rows"]).to be_positive
  ensure
    conn.execute("DROP TABLE IF EXISTS pg_temp.estimator_items")
  end

  it "returns the index creation time" do
    expect(ParadeDB.paradedb_index_created_at("public.mock_items_search_idx")).to be_a(Time)
  end

  it "reports the indexed documents across segments" do
    index = ParadeDB.paradedb_indexes.find { |row| row["indexname"] == "mock_items_search_idx" }
    segments = ParadeDB.paradedb_index_segments("mock_items_search_idx")
    expect(index.fetch("total_docs")).to be_positive
    expect(segments.sum { |row| row.fetch("num_docs") }).to eq(index["total_docs"])
  end

  it "verify_index helper returns checks" do
    rows = ParadeDB.paradedb_verify_index("mock_items_search_idx", sample_rate: 0.1)
    refute_empty rows
    assert_includes rows.first.keys, "check_name"
    assert_includes rows.first.keys, "passed"
  end

  it "verify_all_indexes helper returns checks" do
    rows = ParadeDB.paradedb_verify_all_indexes(index_pattern: "mock_items_search_idx")
    expect(rows).not_to be_empty
    expect(rows).to all(include("indexname" => "mock_items_search_idx", "passed" => true))
  end
end

RSpec.describe "Vector diagnostic SQL" do
  it "renders vector functions and optional query vectors" do
    connection = double("connection")
    allow(connection).to receive(:quote) { |value| "'#{value}'" }
    %i[vector_info vector_config vector_estimator_info].each do |function|
      expect(connection).to receive(:exec_query).with("SELECT * FROM pdb.#{function}('search_idx'::regclass, 'embedding'::text)").and_return(double(to_a: []))
      ParadeDB::Diagnostics.public_send(function, "search_idx", "embedding", connection: connection)
    end
    expect(connection).to receive(:exec_query).with("SELECT * FROM pdb.vector_estimator_info('search_idx'::regclass, 'embedding'::text, ARRAY['[0.1,0.2]']::pdb.vector[])").and_return(double(to_a: []))
    ParadeDB::Diagnostics.vector_estimator_info("search_idx", "embedding", queries: [[0.1, 0.2]], connection: connection)
  end
end
