# frozen_string_literal: true

module Geoblacklight
  ##
  # Transforms and parses a bounding box for various formats
  class BoundingBox
    attr_reader :west, :south, :east, :north

    ##
    # @param [String, Integer, Float] west
    # @param [String, Integer, Float] south
    # @param [String, Integer, Float] east
    # @param [String, Integer, Float] north
    # @raise [Geoblacklight::Exceptions::WrongBoundingBoxFormat] if any coordinate is not a finite number
    def initialize(west, south, east, north)
      @west = parse_coordinate(west)
      @south = parse_coordinate(south)
      @east = parse_coordinate(east)
      @north = parse_coordinate(north)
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

    ##
    # Splits bounding boxes crossing the antimeridian (west > east) into two
    # standard [west, east, north, south] segments on [-180, 180].
    # @return [Array<Array<Float>>]
    def antimeridian_segments
      if west <= east
        [[west, east, north, south]]
      else
        [
          [west, 180.0, north, south],
          [-180.0, east, north, south]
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
    # @param [Integer] precision number of places after the decimal point
    # @return [String]
    def to_decimal_degrees(precision: 3)
      [
        format_coordinate(west, precision, "E", "W"),
        format_coordinate(south, precision, "N", "S"),
        format_coordinate(east, precision, "E", "W"),
        format_coordinate(north, precision, "N", "S")
      ].join(" ")
    end

    # Output a GeoJSON representation of the bounding box
    def to_geojson
      {
        "type" => "Polygon",
        "coordinates" => [
          [
            [west, south],
            [west, north],
            [east, north],
            [east, south],
            [west, south]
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

    def parse_coordinate(value)
      coordinate = Float(value)
      unless coordinate.finite?
        raise Geoblacklight::Exceptions::WrongBoundingBoxFormat, "Bounding box coordinates must be finite numbers"
      end

      coordinate
    rescue ArgumentError, TypeError
      raise Geoblacklight::Exceptions::WrongBoundingBoxFormat, "Bounding box coordinates must be numeric"
    end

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
