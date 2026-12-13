# frozen_string_literal: true

class ComponentCatalogProps < Rafelo::Core::PageProps
  def envelope
    {
      data: { downloadHref: context.urls.app_path("/icon.svg") },
      meta: {},
      query: {},
      pagination: nil,
      can: {}
    }
  end
end
