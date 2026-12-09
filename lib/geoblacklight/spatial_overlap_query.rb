# frozen_string_literal: true

module Geoblacklight
  ##
  # Builds native Apache Solr 9 function query expressions for Harmonic Mean (F1)
  # spatial overlap scoring using the DoublePointField docValues sub-fields
  # automatically indexed by Solr's BBoxField (e.g., solr_bboxtype__minX/maxX/minY/maxY).
  #
  # The spatial similarity score on [0, 1] is defined as:
  #   F1(Q, D) = 2 * P * R / (P + R) = 2 * A(Q ∩ D) / (A(Q) + A(D))
  # where R = A(Q ∩ D) / A(Q) is spatial recall and P = A(Q ∩ D) / A(D) is
  # spatial precision. Returns 0 for disjoint shapes and 1 for identical extents.
  #
  # When combined with edismax keyword queries via multiplicative `boost`,
  # #boost_function wraps F1 as `1 + weight * F1` (default weight: 2.0, range [1, 3]).
  # Because this affine transform is strictly monotonic in F1, map-only (*:*)
  # queries preserve exact Harmonic Mean ordering while keyword + bbox searches
  # prevent very small, global, or zero-area point documents from being crushed
  # by extreme F1 ratios.
  class SpatialOverlapQuery
    DEFAULT_BOOST_WEIGHT = 2.0

    # @param bounding_box [Geoblacklight::BoundingBox] query bounding box Q
    # @param overlap_field [String] Solr BBoxField name (default: "solr_bboxtype")
    def initialize(bounding_box:, overlap_field: "solr_bboxtype")
      @bounding_box = bounding_box
      @overlap_field = overlap_field
    end

    ##
    # Returns a Solr function query computing the normalized Harmonic Mean (F1)
    # spatial similarity score on [0, 1]:
    #   F1(Q, D) = 2 * A(Q ∩ D) / (A(Q) + A(D))
    #
    # If both Q and D have zero area (identical point match passing the
    # Intersects filter), returns 1 to avoid division by zero.
    # @return [String]
    def harmonic_mean_function
      q_area = format("%.15f", bounding_box.spherical_area_units)
      denom = "sum(#{q_area},#{document_area_expr})"
      "if(gt(#{denom},0),div(product(2,#{intersection_area_expr}),#{denom}),1)"
    end

    ##
    # Returns a bounded multiplicative boost function query `1 + weight * F1`
    # on [1, 1 + weight]. Strictly monotonic in F1 for map-only queries, while
    # bounding spatial impact on combined keyword + bbox queries so strong text
    # matches on global, small, or point documents are not zeroed out.
    # @param weight [Numeric, String] spatial boost multiplier (default: 2.0)
    # @return [String]
    def boost_function(weight: DEFAULT_BOOST_WEIGHT)
      format("sum(1,product(%g,%s))", Float(weight), harmonic_mean_function)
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
