# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Live Solr spatial scoring strategies", type: :request do
  let(:solr) { Blacklight.default_index.connection }

  def query_with_strategy(bbox_param, strategy:)
    blacklight_config = Blacklight::Configuration.new.configure do |config|
      config.add_facet_field "dcat_bbox",
        filter_class: Geoblacklight::BboxFilterField,
        filter_query_builder: Geoblacklight::BboxFilterQuery,
        spatial_scoring_strategy: strategy,
        within_boost: "10",
        overlap_boost: "2",
        overlap_field: "solr_bboxtype"
    end

    facet_config = blacklight_config.facet_fields["dcat_bbox"]
    search_state = Blacklight::SearchState.new({bbox: bbox_param}.with_indifferent_access, blacklight_config)
    filter = Geoblacklight::BboxFilterField.new(facet_config, search_state)
    fq, subqueries = Geoblacklight::BboxFilterQuery.new(blacklight_config:).call(filter, {})

    solr_params = {
      "q.alt": "*:*",
      defType: "edismax",
      fq: fq,
      fl: "id,dct_title_s,score",
      rows: 20
    }.merge(subqueries)

    solr.get("select", params: solr_params)["response"]["docs"]
  end

  describe "California statewide viewport (-124.4 32.55 -114.2 42.0)" do
    let(:ca_bbox) { "-124.4 32.55 -114.2 42.0" }
    let(:ca_statewide_id) { "usgs-htmc-index-ca-24000" }
    let(:tiny_clearwater_id) { "stanford-bc576pk4911" }
    let(:global_bluemarble_id) { "nasa-gibs-bluemarble_shadedrelief_bathymetry" }

    it "reproduces legacy IsWithin^10 failure where tiny LA sheet outranks statewide CA map" do
      docs = query_with_strategy(ca_bbox, strategy: "legacy")
      ids = docs.map { |d| d["id"] }
      expect(ids.index(tiny_clearwater_id)).to be < ids.index(ca_statewide_id)
    end

    it "ties global Blue Marble with statewide CA under Phase 2 intersection_area strategy" do
      docs = query_with_strategy(ca_bbox, strategy: "intersection_area")
      ca_doc = docs.find { |d| d["id"] == ca_statewide_id }
      bm_doc = docs.find { |d| d["id"] == global_bluemarble_id }
      expect(bm_doc["score"]).to be_within(1.0).of(ca_doc["score"])
    end

    it "ranks statewide CA #1 with [0, 1] score under Phase 3 harmonic_mean strategy" do
      docs = query_with_strategy(ca_bbox, strategy: "harmonic_mean")
      expect(docs.first["id"]).to eq(ca_statewide_id)
      expect(docs.first["score"]).to be_within(0.005).of(0.983)
      expect(docs.map { |d| d["score"] }).to all(be_between(0.0, 1.0).inclusive)

      tiny_doc = docs.find { |d| d["id"] == tiny_clearwater_id }
      bm_doc = docs.find { |d| d["id"] == global_bluemarble_id }
      expect(tiny_doc["score"]).to be < 0.001
      expect(bm_doc["score"]).to be < 0.01
    end
  end

  describe "Illinois statewide viewport (-91.5 37.0 -87.5 42.5)" do
    let(:il_bbox) { "-91.5 37.0 -87.5 42.5" }

    it "ranks all three statewide Illinois maps #1-#3 under harmonic_mean" do
      docs = query_with_strategy(il_bbox, strategy: "harmonic_mean")
      expect(docs[0]["score"]).to be_within(0.005).of(0.994)
      expect(docs[1]["score"]).to be_within(0.005).of(0.971)
      expect(docs[2]["score"]).to be_within(0.005).of(0.921)
      expect(docs.map { |d| d["score"] }).to all(be_between(0.0, 1.0).inclusive)
    end
  end

  describe "Antimeridian-crossing Pacific viewport (150.0 -20.0 -140.0 50.0)" do
    let(:pacific_bbox) { "150.0 -20.0 -140.0 50.0" }

    it "scores antimeridian-crossing documents accurately on [0, 1] under harmonic_mean" do
      docs = query_with_strategy(pacific_bbox, strategy: "harmonic_mean")
      expect(docs).not_to be_empty
      expect(docs.first["score"]).to be_within(0.005).of(0.485)
      expect(docs.map { |d| d["score"] }).to all(be_between(0.0, 1.0).inclusive)
    end
  end
end
