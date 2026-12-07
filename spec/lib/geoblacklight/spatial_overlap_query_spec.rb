# frozen_string_literal: true

require "spec_helper"

RSpec.describe Geoblacklight::SpatialOverlapQuery do
  let(:bounding_box) { Geoblacklight::BoundingBox.new(-124.4, 32.55, -114.2, 42.0) }
  subject(:query_builder) { described_class.new(bounding_box: bounding_box) }

  describe "#intersection_area_function" do
    it "builds a spherical intersection-area Solr function query in km^2" do
      expr = query_builder.intersection_area_function
      expect(expr).to start_with("product(")
      expect(expr).to include("field(solr_bboxtype__minX)")
      expect(expr).to include("field(solr_bboxtype__maxX)")
      expect(expr).to include("field(solr_bboxtype__minY)")
      expect(expr).to include("field(solr_bboxtype__maxY)")
      expect(expr).to include("sin(rad(")
    end

    it "sums two intersection segments when the query crosses the antimeridian" do
      xdl_box = Geoblacklight::BoundingBox.new(150.0, -20.0, -140.0, 50.0)
      expr = described_class.new(bounding_box: xdl_box).intersection_area_function
      expect(expr).to include("sum(product(")
      expect(expr).to include("180")
      expect(expr).to include("-180")
    end
  end

  describe "#harmonic_mean_function" do
    it "builds a guarded 2*A(Q∩D)/(A(Q)+A(D)) Solr function query" do
      expr = query_builder.harmonic_mean_function
      expect(expr).to start_with("if(gt(sum(")
      expect(expr).to include("div(product(2,")
      expect(expr).to end_with(",1)")
    end

    it "uses a custom overlap_field when specified" do
      expr = described_class.new(bounding_box: bounding_box, overlap_field: "custom_bbox").harmonic_mean_function
      expect(expr).to include("field(custom_bbox__minX)")
      expect(expr).not_to include("solr_bboxtype")
    end
  end
end
