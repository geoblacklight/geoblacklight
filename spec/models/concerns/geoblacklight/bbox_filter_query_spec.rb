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

    it "returns an BoundingBox envelope" do
      expect(bbox_filter_query.envelope_bounds).to eq("ENVELOPE(-180, 120, 80, -80)")
    end
  end

  describe "#boost" do
    context "without an explicit boost" do
      before do
        facet_config.within_boost = nil
        result
      end

      it "returns an default boost value" do
        expect(bbox_filter_query.boost).to eq("^10")
      end
    end

    context "with an explicit boost" do
      before do
        facet_config.within_boost = 99
        result
      end

      it "applies boost based on configuration" do
        expect(bbox_filter_query.boost).to eq("^99")
      end
    end
  end

  describe "#relevancy_boost" do
    let(:relevancy_boost) { result.last }

    context "with default harmonic_mean strategy" do
      it "applies a Harmonic Mean spatial_score via multiplicative boost" do
        expect(relevancy_boost[:boost]).to eq(["$spatial_score"])
        expect(relevancy_boost[:spatial_score]).to include("div(product(2,")
        expect(relevancy_boost).not_to have_key(:bq)
      end

      it "preserves existing boost parameters" do
        solr_params[:boost] = ["existing_boost"]
        expect(relevancy_boost[:boost]).to eq(["existing_boost", "$spatial_score"])
      end
    end

    context "with intersection_area strategy" do
      before do
        facet_config.spatial_scoring_strategy = "intersection_area"
      end

      it "applies a raw spherical intersection-area spatial_score via boost" do
        expect(relevancy_boost[:boost]).to eq(["$spatial_score"])
        expect(relevancy_boost[:spatial_score]).to start_with("product(")
        expect(relevancy_boost[:spatial_score]).not_to include("div(product(2,")
      end
    end

    context "with legacy strategy" do
      before do
        facet_config.spatial_scoring_strategy = "legacy"
      end

      it "returns an IsWithin bq relevancy_boost" do
        expect(relevancy_boost[:bq].to_s).to include("IsWithin")
      end

      context "with overlap boost" do
        before do
          facet_config.overlap_boost = 2
        end

        it "applies overlapRatio" do
          expect(relevancy_boost[:bf].to_s).to include("$overlap^2")
        end
      end

      context "without an overlap boost" do
        before do
          facet_config.overlap_boost = nil
        end

        it "does not apply overlapRatio" do
          expect(relevancy_boost).not_to have_key(:overlap)
        end
      end

      context "when local boost parameter is present" do
        before do
          solr_params[:bf] = ["local_boost^5"]
          facet_config.overlap_boost = 2
        end

        it "appends overlap and includes the local boost" do
          expect(relevancy_boost[:bf].to_s).to include("$overlap^2")
          expect(relevancy_boost[:bf].to_s).to include("local_boost^5")
        end
      end
    end
  end

  describe "#intersects_filter" do
    let(:intersects_filter) { result.first }

    it "returns an Intersects query" do
      expect(intersects_filter).to include("Intersects")
    end
  end
end
