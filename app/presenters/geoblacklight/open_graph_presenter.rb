# frozen_string_literal: true

module Geoblacklight
  # Derives additional open graph metadata tags for a document
  # For the defaults, see Blacklight::OpenGraphPresenter
  class OpenGraphPresenter < Blacklight::OpenGraphPresenter
    def description
      document.description_text.truncate(125, separator: /\s/)
    end

    def image
      document.thumbnail_url
    end
  end
end
