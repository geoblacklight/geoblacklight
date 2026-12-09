# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Live Solr Harmonic Mean spatial scoring", type: :request do
  let(:solr) { Blacklight.default_index.connection }

  def spatial_search(bbox_param, q: nil, overlap_boost: "2")
    blacklight_config = Blacklight::Configuration.new.configure do |config|
      config.add_facet_field "dcat_bbox",
        filter_class: Geoblacklight::BboxFilterField,
        filter_query_builder: Geoblacklight::BboxFilterQuery,
        overlap_boost: overlap_boost,
        overlap_field: "solr_bboxtype"
    end

    facet_config = blacklight_config.facet_fields["dcat_bbox"]
    search_state = Blacklight::SearchState.new({bbox: bbox_param}.with_indifferent_access, blacklight_config)
    filter = Geoblacklight::BboxFilterField.new(facet_config, search_state)
    fq, subqueries = Geoblacklight::BboxFilterQuery.new(blacklight_config:).call(filter, {})

    solr_params = {
      defType: "edismax",
      fq: fq,
      fl: "id,dct_title_s,score",
      rows: 20
    }.merge(subqueries)

    if q
      solr_params[:q] = q
    else
      solr_params[:"q.alt"] = "*:*"
    end

    solr.get("select", params: solr_params)["response"]["docs"]
  end

  describe "map-only (*:*) spatial ranking" do
    it "ranks statewide California #1 ahead of small inside-viewport and global layers" do
      docs = spatial_search("-124.4 32.55 -114.2 42.0")
      ca_statewide_id = "usgs-htmc-index-ca-24000"
      tiny_clearwater_id = "stanford-bc576pk4911"
      global_bluemarble_id = "nasa-gibs-bluemarble_shadedrelief_bathymetry"

      expect(docs.first["id"]).to eq(ca_statewide_id)
      # Bounded boost 1 + 2 * F1 maps [0, 1] strictly monotonically onto [1, 3]
      expect(docs.first["score"]).to be_within(0.01).of(1.0 + 2.0 * 0.983)
      expect(docs.map { |d| d["score"] }).to all(be_between(1.0, 3.0).inclusive)

      tiny_doc = docs.find { |d| d["id"] == tiny_clearwater_id }
      bm_doc = docs.find { |d| d["id"] == global_bluemarble_id }
      expect(tiny_doc["score"]).to be < 1.01
      expect(bm_doc["score"]).to be < 1.02
    end

    it "ranks all three statewide Illinois maps #1-#3 without prefix-tree boundary cliffs" do
      docs = spatial_search("-91.5 37.0 -87.5 42.5")
      expect(docs[0]["score"]).to be_within(0.01).of(1.0 + 2.0 * 0.994)
      expect(docs[1]["score"]).to be_within(0.01).of(1.0 + 2.0 * 0.971)
      expect(docs[2]["score"]).to be_within(0.01).of(1.0 + 2.0 * 0.921)
      expect(docs.map { |d| d["score"] }).to all(be_between(1.0, 3.0).inclusive)
    end

    it "scores antimeridian-crossing Pacific queries accurately" do
      docs = spatial_search("150.0 -20.0 -140.0 50.0")
      expect(docs).not_to be_empty
      expect(docs.first["score"]).to be_within(0.01).of(1.0 + 2.0 * 0.485)
      expect(docs.map { |d| d["score"] }).to all(be_between(1.0, 3.0).inclusive)
    end
  end

  describe "combined keyword + bounding-box searches" do
    it "preserves strong title matches on small local documents inside a large US viewport" do
      docs = spatial_search("-125.0 24.0 -66.0 50.0", q: "princeton")
      ids = docs.map { |d| d["id"] }

      # Local Princeton, Mercer County, NJ maps must rank ahead of broader
      # regional/state records that only match Princeton as provider
      expect(ids.first(5)).to include("princeton-1r66j405w", "princeton-n009w382v", "princeton-jq085m62x")
      expect(ids.index("princeton-1r66j405w")).to be < ids.index("princeton-02870w62c")
      expect(ids.index("princeton-1r66j405w")).to be < ids.index("princeton-t722hd30j")
    end

    it "preserves strong text matches on global layers inside a tight city viewport" do
      image_docs = spatial_search("-74.26 40.48 -73.70 40.92", q: "image")
      expect(image_docs.first["id"]).to eq("nasa-gibs-modis_aqua_l3_ndvi_monthly")

      bm_docs = spatial_search("-74.26 40.48 -73.70 40.92", q: "blue marble")
      expect(bm_docs.first["id"]).to eq("nasa-gibs-bluemarble_shadedrelief_bathymetry")
      expect(bm_docs.first["score"]).to be > 10.0
    end

    it "promotes better-fitting statewide layers when keyword relevance is comparable" do
      ny_docs = spatial_search("-80.0 40.4 -71.8 45.1", q: "new york")
      ny_ids = ny_docs.map { |d| d["id"] }
      expect(ny_ids.first(2)).to match_array(["cugir-008186", "cugir-008186-no-downloadurl"])
      expect(ny_ids.index("cugir-008186")).to be < ny_ids.index("nyu-2451-34564")

      il_docs = spatial_search("-91.55 36.95 -87.45 42.55", q: "illinois")
      il_ids = il_docs.map { |d| d["id"] }
      statewide_il = [
        "90f14ff4-1359-4beb-b931-5cb41d20ab90",
        "5f92e192-7e3f-4ec7-a193-8c165288560a",
        "32653ed6-8d83-4692-8a06-bf13ffe2c018"
      ]
      expect(il_ids.first(3)).to match_array(statewide_il)
    end

    it "retains positive textual scores for zero-area point geometries inside the viewport" do
      point_id = "spec-point-geometry-nyc"
      solr.add(
        id: point_id,
        dct_title_s: "Central Park Weather Station Sensor Point",
        dct_title_sort: "Central Park Weather Station Sensor Point",
        dct_accessRights_s: "Public",
        schema_provider_s: "GeoBlacklight Community",
        gbl_resourceClass_sm: ["Datasets"],
        dcat_bbox: "ENVELOPE(-73.9654, -73.9654, 40.7829, 40.7829)"
      )
      solr.commit

      docs = spatial_search("-74.26 40.48 -73.70 40.92", q: "Central Park Weather Station")
      point_doc = docs.find { |d| d["id"] == point_id }
      expect(point_doc).not_to be_nil
      expect(point_doc["score"]).to be > 0.0
    ensure
      solr.delete_by_id(point_id)
      solr.commit
    end
  end
end
