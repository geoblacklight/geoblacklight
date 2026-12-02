# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Open Graph metadata", type: :request do
  let(:response_page) { Capybara.string(response.body) }

  # <meta> tags live in <head>, which Capybara treats as not visible
  def og(property)
    response_page.find("meta[property='#{property}']", visible: false)[:content]
  end

  def have_og(property)
    have_css("meta[property='#{property}']", visible: false)
  end

  context "with a document that has a long description and a thumbnail" do
    before { get solr_document_path("stanford-dp018hs9766") }

    it "uses the document title" do
      expect(og("og:title")).to eq "1-Meter Shaded Relief Multibeam Bathymetry Image (Color): Elkhorn Slough, California, 2005"
    end

    it "uses the description, truncated on a word boundary" do
      expect(og("og:description")).to eq "Restricted raster layer with COG and metadata in ISO 19139. " \
        "This layer is a 10-color shaded relief GeoTIFF that contains..."
    end

    it "uses the thumbnail" do
      expect(og("og:image")).to eq "https://stacks.stanford.edu/image/iiif/dp018hs9766%2Fes2005_1m_10color/full/!400,400/0/default.jpg"
    end
  end

  context "when thumbnails are disabled" do
    before do
      allow(Geoblacklight.configuration).to receive_messages(thumbnails_enabled: false)
      get solr_document_path("stanford-dp018hs9766")
    end

    it "omits og:image" do
      expect(response_page).not_to have_og("og:image")
    end
  end

  context "with a document that has no description or thumbnail" do
    before { get solr_document_path("usgs-tnm-index-dem1") }

    it "omits og:description" do
      expect(response_page).not_to have_og("og:description")
    end

    it "omits og:image" do
      expect(response_page).not_to have_og("og:image")
    end
  end
end
