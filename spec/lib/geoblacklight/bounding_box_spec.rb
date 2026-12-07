# frozen_string_literal: true

require "spec_helper"

RSpec.describe Geoblacklight::BoundingBox do
  describe "#initialize" do
    it "handles multiple input types as arguments" do
      expect(described_class.new("1", "1", "1", "1")).to be_an described_class
      expect(described_class.new(1, 2, 3, 3)).to be_an described_class
      expect(described_class.new(1.1, 2.1, 3.1, 3.1)).to be_an described_class
    end
  end
  describe "#to_envelope" do
    let(:example_box) { described_class.new(-160, -80, 120, 70) }
    it "creates an envelope syntax version of the bounding box" do
      expect(example_box.to_envelope).to eq "ENVELOPE(-160, 120, 70, -80)"
    end
  end
  describe "#to_geojson" do
    let(:example_box) { described_class.new(-160, -80, 120, 70) }

    it "creates a GeoJSON polygon around the bounding box" do
      expect(JSON.parse(example_box.to_geojson)).to eq(
        "type" => "Polygon",
        "coordinates" => [[
          [-160.0, -80.0],
          [-160.0, 70.0],
          [120.0, 70.0],
          [120.0, -80.0],
          [-160.0, -80.0]
        ]]
      )
    end
  end
  describe "#to_decimal_degrees" do
    it "rounds each coordinate to three decimal places with a degree symbol and hemisphere" do
      box = described_class.new(-18.97461025478958, 10.024127812187103, 25.1236, 40.0004)
      expect(box.to_decimal_degrees).to eq "18.975°W 10.024°N 25.124°E 40°N"
    end

    it "accepts string coordinates" do
      box = described_class.new("-71.99951", "-42.016666", "-70.5", "42.99951")
      expect(box.to_decimal_degrees).to eq "72°W 42.017°S 70.5°W 43°N"
    end

    it "drops trailing zeros" do
      box = described_class.new(-100.1, 10.25, 100, 20.0)
      expect(box.to_decimal_degrees).to eq "100.1°W 10.25°N 100°E 20°N"
    end

    it "leaves off the hemisphere for coordinates that round to zero" do
      box = described_class.new(-0.0004, 0, 180, 90)
      expect(box.to_decimal_degrees).to eq "0° 0° 180°E 90°N"
    end

    it "supports a different precision" do
      box = described_class.new(-18.97461025478958, 10.024127812187103, 25.1036, 40)
      expect(box.to_decimal_degrees(precision: 2)).to eq "18.97°W 10.02°N 25.1°E 40°N"
    end

    it "keeps zeros in whole numbers when rounding to zero places" do
      box = described_class.new(-100.4, 10, 25.6, 40)
      expect(box.to_decimal_degrees(precision: 0)).to eq "100°W 10°N 26°E 40°N"
    end

    it "falls back to the Solr rectangle syntax for non-numeric coordinates" do
      box = described_class.new("west", "-80", "120", "70")
      expect(box.to_decimal_degrees).to eq "west -80 120 70"
    end
  end
  describe "#from_rectangle" do
    let(:example_box) { described_class.from_rectangle("-160 -80 120 70") }
    it "parses and creates a Geoblacklight::BoundingBox from a Solr lat-lon" do
      expect(example_box).to be_an described_class
      expect(example_box.to_envelope).to eq "ENVELOPE(-160, 120, 70, -80)"
    end
    it "checks for valididity" do
      expect { described_class.from_rectangle("-160 -80 120") }.to raise_error Geoblacklight::Exceptions::WrongBoundingBoxFormat
    end
  end

  describe "numeric coordinates and spherical area helpers" do
    it "exposes min_x, max_x, min_y, and max_y as floats" do
      box = described_class.new("-124.4", "32.55", "-114.2", "42.0")
      expect([box.min_x, box.max_x, box.min_y, box.max_y]).to eq([-124.4, -114.2, 32.55, 42.0])
    end

    it "returns a single segment for standard bounding boxes" do
      box = described_class.new(-124.4, 32.55, -114.2, 42.0)
      expect(box.antimeridian_segments).to eq([[-124.4, -114.2, 42.0, 32.55]])
    end

    it "splits antimeridian-crossing bounding boxes into two segments" do
      box = described_class.new(150.0, -20.0, -140.0, 50.0)
      expect(box.antimeridian_segments).to eq([
        [150.0, 180.0, 50.0, -20.0],
        [-180.0, -140.0, 50.0, -20.0]
      ])
    end

    it "computes spherical area units accurately for standard and antimeridian boxes" do
      standard = described_class.new(0, 0, 10, 30)
      expect(standard.spherical_area_units).to be_within(1e-9).of(10.0 * Math.sin(30.0 * Math::PI / 180.0))

      antimeridian = described_class.new(170, 0, -170, 30)
      expect(antimeridian.spherical_area_units).to be_within(1e-9).of(20.0 * Math.sin(30.0 * Math::PI / 180.0))

      point = described_class.new(-120, 35, -120, 35)
      expect(point.spherical_area_units).to eq(0.0)
    end
  end
end
