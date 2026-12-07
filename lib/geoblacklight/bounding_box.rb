# frozen_string_literal: true

module Geoblacklight
  ##
  # Transforms and parses a bounding box for various formats
  class BoundingBox
    ##
    # @param [String, Integer, Float] west
    # @param [String, Integer, Float] south
    # @param [String, Integer, Float] east
    # @param [String, Integer, Float] north
    def initialize(west, south, east, north)
      @west = west
      @south = south
      @east = east
      @north = north
      # TODO: check for valid Geometry and raise if not
    end

    ##
    # Returns a bounding box in ENVELOPE syntax
    # @return [String]
    def to_envelope
      "ENVELOPE(#{west}, #{east}, #{north}, #{south})"
    end

    def to_param
      "#{west} #{south} #{east} #{north}"
    end

    # Numeric bounding coordinates in decimal degrees
    def min_x = Float(west)

    def max_x = Float(east)

    def min_y = Float(south)

    def max_y = Float(north)

    ##
    # Splits bounding boxes crossing the antimeridian (min_x > max_x) into two
    # standard [west, east, north, south] segments on [-180, 180].
    # @return [Array<Array<Float>>]
    def antimeridian_segments
      if min_x <= max_x
        [[min_x, max_x, max_y, min_y]]
      else
        [
          [min_x, 180.0, max_y, min_y],
          [-180.0, max_x, max_y, min_y]
        ]
      end
    end

    ##
    # Spherical rectangle area in degree-longitude * delta(sin(latitude)) units.
    # Proportional to true WGS84 spherical surface area (km^2 = value * (pi/180) * R^2);
    # the proportionality constant cancels identically in normalized area ratios.
    # @return [Float]
    def spherical_area_units
      antimeridian_segments.sum do |w, e, n, s|
        dlon = [e - w, 0.0].max
        dsin = [Math.sin(n * Math::PI / 180.0) - Math.sin(s * Math::PI / 180.0), 0.0].max
        dlon * dsin
      end
    end

    ##
    # Returns a human-readable version of the bounding box as "W S E N" in
    # decimal degrees with a hemisphere, rounded to at most a given number of
    # places, e.g. "18.975°W 10.024°N 25.1°E 40°N"
    # Falls back to the Solr rectangle syntax if a coordinate isn't numeric.
    # @param [Integer] precision number of places after the decimal point
    # @return [String]
    def to_decimal_degrees(precision: 3)
      coordinates = [west, south, east, north].map { |coordinate| Float(coordinate, exception: false) }
      return to_param if coordinates.any?(&:nil?)

      w, s, e, n = coordinates
      [
        format_coordinate(w, precision, "E", "W"),
        format_coordinate(s, precision, "N", "S"),
        format_coordinate(e, precision, "E", "W"),
        format_coordinate(n, precision, "N", "S")
      ].join(" ")
    end

    # Output a GeoJSON representation of the bounding box
    def to_geojson
      {
        "type" => "Polygon",
        "coordinates" => [
          [
            [west.to_f, south.to_f],
            [west.to_f, north.to_f],
            [east.to_f, north.to_f],
            [east.to_f, south.to_f],
            [west.to_f, south.to_f]
          ]
        ]
      }.to_json
    end

    ##
    # Create a Geoblacklight::BoundingBox from a Solr rectangle syntax
    # @param [String] bbox as "W S E N"
    # @return [Geoblacklight::BoundingBox]
    def self.from_rectangle(rectangle)
      rectangle_array = rectangle.is_a?(String) ? rectangle.split : []
      message = 'Bounding box should be a string in Solr rectangle syntax e.g."W S E N"'
      fail Geoblacklight::Exceptions::WrongBoundingBoxFormat, message if rectangle_array.count != 4
      new(
        rectangle_array[0],
        rectangle_array[1],
        rectangle_array[2],
        rectangle_array[3]
      )
    end

    private

    attr_reader :west, :south, :east, :north

    # Round before picking the hemisphere so that a coordinate that rounds to
    # zero gets none, e.g. "0°" rather than "0°W". Trailing zeros are dropped,
    # but only after a decimal point, so that "100" stays "100".
    def format_coordinate(coordinate, precision, positive, negative)
      rounded = coordinate.round(precision)
      hemisphere = if rounded.zero?
        ""
      elsif rounded.negative?
        negative
      else
        positive
      end

      number = format("%.#{precision}f", rounded.abs)
      number = number.sub(/\.?0+\z/, "") if precision.positive?

      "#{number}°#{hemisphere}"
    end
  end
end
