# frozen_string_literal: true

require "spec_helper"

RSpec.describe Geoblacklight::BboxFilterQuery do
  # Subject
  subject(:bbox_filter_query) { described_class.new(blacklight_config:) }
  let(:result) { bbox_filter_query.call(filter, solr_params) }
  let(:solr_params) { {} }

  # Search State
  let(:search_state) { Blacklight::SearchState.new(params.with_indifferent_access, blacklight_config) }

  let(:params) do
    {bbox: "-180 -80 120 80"}
  end

  let(:blacklight_config) do
    Blacklight::Configuration.new.configure do |config|
      config.add_facet_field "bbox", filter_class: Geoblacklight::BboxFilterField
    end
  end
  let(:facet_config) { blacklight_config.facet_fields["bbox"] }

  # Filter
  let(:filter) { Geoblacklight::BboxFilterField.new(facet_config, search_state) }

  describe "#initialize" do
    it "initializes as a BboxFilterQuery object" do
      expect(bbox_filter_query).to be_a described_class
    end
  end

  describe "#envelope_bounds" do
    before do
      result
    end

    it "returns a BoundingBox envelope" do
      expect(bbox_filter_query.envelope_bounds).to eq("ENVELOPE(-180.0, 120.0, 80.0, -80.0)")
    end
  end

  describe "#relevancy_boost" do
    let(:relevancy_boost) { result.last }

    it "applies a bounded Harmonic Mean spatial_score via multiplicative boost" do
      expect(relevancy_boost[:boost]).to eq(["$spatial_score"])
      expect(relevancy_boost[:spatial_score]).to start_with("sum(1,product(2,")
      expect(relevancy_boost[:spatial_score]).to include("div(product(2,")
      expect(relevancy_boost).not_to have_key(:bq)
    end

    it "uses configured overlap_boost as the spatial multiplier weight" do
      facet_config.overlap_boost = "4"
      expect(relevancy_boost[:spatial_score]).to start_with("sum(1,product(4,")
    end

    it "preserves existing boost parameters" do
      solr_params[:boost] = ["existing_boost"]
      expect(relevancy_boost[:boost]).to eq(["existing_boost", "$spatial_score"])
    end
  end

  describe "#intersects_filter" do
    let(:intersects_filter) { result.first }

    it "returns an Intersects query" do
      expect(intersects_filter).to include("Intersects")
    end
  end
end
