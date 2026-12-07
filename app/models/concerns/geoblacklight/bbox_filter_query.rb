# frozen_string_literal: true

module Geoblacklight
  ##
  # Builds Solr filter and relevancy scoring parameters for bounding-box map
  # searches (:bbox facet).
  #
  # Supports three configurable spatial scoring strategies:
  # - "harmonic_mean" (default): scores each intersecting document on [0, 1]
  #   using the Harmonic Mean (F1) of spatial precision and recall,
  #   S(Q, D) = 2 * A(Q ∩ D) / (A(Q) + A(D)), applied via Solr's multiplicative
  #   edismax `boost` parameter.
  # - "intersection_area": baseline strategy scoring strictly by spherical
  #   intersection area A(Q ∩ D) in square kilometers via `boost`.
  # - "legacy": original GeoBlacklight `IsWithin` bq boost plus Solr
  #   BBoxField `overlapRatio` bf boost.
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
      case scoring_strategy
      when "legacy"
        legacy_relevancy_boost(solr_params)
      when "intersection_area"
        spatial_function_boost(solr_params, spatial_overlap_query.intersection_area_function)
      else
        spatial_function_boost(solr_params, spatial_overlap_query.harmonic_mean_function)
      end
    end

    def envelope_bounds
      bounding_box.to_envelope
    end

    def boost
      "^#{field_config.within_boost || "10"}"
    end

    private

    def bounding_box
      @filter.values.first
    end

    def field_config
      @filter.config
    end

    def scoring_strategy
      (field_config.spatial_scoring_strategy || Geoblacklight.configuration.spatial_scoring_strategy).to_s
    end

    def overlap_field
      field_config.overlap_field || Geoblacklight.configuration.fields.overlap_field
    end

    def spatial_overlap_query
      Geoblacklight::SpatialOverlapQuery.new(
        bounding_box: bounding_box,
        overlap_field: overlap_field
      )
    end

    # Applies a native Solr 9 function query via edismax's multiplicative
    # `boost` parameter, preserving any existing boost functions.
    def spatial_function_boost(solr_params, function_expr)
      boosted_params = {}
      boosted_params[:boost] = Array(solr_params[:boost]).dup
      boosted_params[:spatial_score] = function_expr
      boosted_params[:boost] << "$spatial_score"
      boosted_params
    end

    # Legacy GeoBlacklight scoring: binary IsWithin^10 bq + Solr overlapRatio^2 bf.
    def legacy_relevancy_boost(solr_params)
      boosted_params = solr_params.slice(:bq, :bf)

      boosted_params[:bq] ||= []
      boosted_params[:bq] << "#{@filter.key}:\"IsWithin(#{envelope_bounds})\"#{boost}"

      if field_config.overlap_boost
        boosted_params[:bf] ||= []
        boosted_params[:overlap] =
          "{!field uf=* defType=lucene f=#{overlap_field} score=overlapRatio}Intersects(#{envelope_bounds})"
        boosted_params[:bf] << "$overlap^#{field_config.overlap_boost}"
      end

      boosted_params
    end
  end
end
