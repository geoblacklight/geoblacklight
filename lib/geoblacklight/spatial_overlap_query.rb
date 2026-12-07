# frozen_string_literal: true

module Geoblacklight
  ##
  # Builds native Apache Solr 9 function query expressions for spatial overlap
  # scoring using the DoublePointField docValues sub-fields automatically
  # indexed by Solr's BBoxField (e.g., solr_bboxtype__minX/maxX/minY/maxY).
  #
  # Supports two area-based spatial scoring modes:
  # - Intersection area (Phase 2 baseline): raw spherical intersection area
  #   A(Q ∩ D) in square kilometers.
  # - Harmonic Mean / F1 (Phase 3 target): normalized similarity score on [0, 1]
  #   defined as S(Q, D) = 2 * P * R / (P + R) = 2 * A(Q ∩ D) / (A(Q) + A(D)),
  #   where R = A(Q ∩ D) / A(Q) is spatial recall and P = A(Q ∩ D) / A(D) is
  #   spatial precision. Returns 0 for disjoint shapes and 1 for identical extents.
  class SpatialOverlapQuery
    # Mean WGS84 Earth radius in kilometers, used to scale unit spherical area
    # into square kilometers for raw intersection-area scoring.
    EARTH_RADIUS_KM = 6371.0088
    DEG_SIN_TO_KM2 = (Math::PI / 180.0) * (EARTH_RADIUS_KM**2)

    # @param bounding_box [Geoblacklight::BoundingBox] query bounding box Q
    # @param overlap_field [String] Solr BBoxField name (default: "solr_bboxtype")
    def initialize(bounding_box:, overlap_field: "solr_bboxtype")
      @bounding_box = bounding_box
      @overlap_field = overlap_field
    end

    ##
    # Returns a Solr function query computing the spherical intersection area
    # A(Q ∩ D) in square kilometers between the query box Q and each document D.
    # @return [String]
    def intersection_area_function
      format("product(%.10f,%s)", DEG_SIN_TO_KM2, intersection_area_expr)
    end

    ##
    # Returns a Solr function query computing the normalized Harmonic Mean (F1)
    # spatial similarity score on [0, 1]:
    #   S(Q, D) = 2 * A(Q ∩ D) / (A(Q) + A(D))
    #
    # If both Q and D have zero area (identical point match passing the
    # Intersects filter), returns 1 to avoid division by zero.
    # @return [String]
    def harmonic_mean_function
      q_area = format("%.15f", bounding_box.spherical_area_units)
      denom = "sum(#{q_area},#{document_area_expr})"
      "if(gt(#{denom},0),div(product(2,#{intersection_area_expr}),#{denom}),1)"
    end

    private

    attr_reader :bounding_box, :overlap_field

    def min_x_field = "field(#{overlap_field}__minX)"

    def max_x_field = "field(#{overlap_field}__maxX)"

    def min_y_field = "field(#{overlap_field}__minY)"

    def max_y_field = "field(#{overlap_field}__maxY)"

    # Spherical area of document D in (deg_lon * delta_sin_lat) units.
    # Handles antimeridian-crossing documents where minX > maxX by wrapping
    # longitude span as 360 - (minX - maxX).
    def document_area_expr
      doc_dlon = "if(gt(#{min_x_field},#{max_x_field})," \
                 "sub(360,sub(#{min_x_field},#{max_x_field}))," \
                 "sub(#{max_x_field},#{min_x_field}))"
      doc_dsin = "max(0,sub(sin(rad(#{max_y_field})),sin(rad(#{min_y_field}))))"
      "product(#{doc_dlon},#{doc_dsin})"
    end

    # Spherical intersection area A(Q ∩ D) in (deg_lon * delta_sin_lat) units,
    # summed across antimeridian segments when Q crosses +/-180 degrees.
    def intersection_area_expr
      terms = bounding_box.antimeridian_segments.map do |qw, qe, qn, qs|
        inter_dsin = "max(0,sub(sin(rad(min(#{qn},#{max_y_field}))),sin(rad(max(#{qs},#{min_y_field})))))"
        dlon_normal = "max(0,sub(min(#{qe},#{max_x_field}),max(#{qw},#{min_x_field})))"
        dlon_xdl_east = "max(0,sub(min(#{qe},180),max(#{qw},#{min_x_field})))"
        dlon_xdl_west = "max(0,sub(min(#{qe},#{max_x_field}),max(#{qw},-180)))"
        inter_dlon = "if(gt(#{min_x_field},#{max_x_field})," \
                     "sum(#{dlon_xdl_east},#{dlon_xdl_west})," \
                     "#{dlon_normal})"
        "product(#{inter_dlon},#{inter_dsin})"
      end

      (terms.length == 1) ? terms.first : "sum(#{terms.join(",")})"
    end
  end
end
