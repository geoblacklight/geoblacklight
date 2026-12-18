# frozen_string_literal: true

module Geoblacklight
  ##
  # Builds Solr filter and relevancy scoring parameters for bounding-box map
  # searches (:bbox facet).
  #
  # Filters intersecting records via `dcat_bbox:"Intersects(ENVELOPE(...))"` and
  # ranks them using a bounded Harmonic Mean (F1) spatial overlap multiplier
  # (`1 + overlap_boost * F1`) applied via Solr edismax's multiplicative `boost`
  # parameter while preserving any existing boost functions.
  class BboxFilterQuery
    def call(filter, solr_params)
      @filter = filter
      [intersects_filter, relevancy_boost(solr_params)]
    end

    def initialize(blacklight_config:)
      @blacklight_config = blacklight_config
    end

    def intersects_filter
      "#{@filter.key}:\"Intersects(#{envelope_bounds})\""
    end

    def relevancy_boost(solr_params)
      boosted_params = {}
      boosted_params[:boost] = Array(solr_params[:boost]).dup
      boosted_params[:spatial_score] = spatial_overlap_query.boost_function(weight: overlap_boost)
      boosted_params[:boost] << "$spatial_score"
      boosted_params
    end

    def envelope_bounds
      bounding_box.to_envelope
    end

    private

    def bounding_box
      @filter.values.first
    end

    def field_config
      @filter.config
    end

    def overlap_field
      field_config.overlap_field || Geoblacklight.configuration.fields.overlap_field
    end

    def overlap_boost
      field_config.overlap_boost || Geoblacklight::SpatialOverlapQuery::DEFAULT_BOOST_WEIGHT
    end

    def spatial_overlap_query
      Geoblacklight::SpatialOverlapQuery.new(
        bounding_box: bounding_box,
        overlap_field: overlap_field
      )
    end
  end
end
