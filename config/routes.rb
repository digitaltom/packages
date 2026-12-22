Rails.application.routes.draw do
  # Returns 200 if the app boots, for load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"
  # Lets browsers add the search as a search engine. The layout links it.
  get "opensearch.xml" => "home#opensearch", as: :opensearch, format: false, defaults: { format: :xml }
  # The latest updates as an Atom feed, with the filters distro and pkg. The layout links it.
  get "updates.atom" => "home#feed", as: :feed, format: false, defaults: { format: :atom }
  # The totals of the catalog and the status of each repository, as bin/rails catalog:status shows them.
  get "stats" => "stats#show", as: :stats
  # Keys and package names can contain dots, such as leap-16.0 or python3.13, so these routes take no format.
  resources :distributions, only: %i[index show], param: :key, format: false, constraints: { key: %r{[^/]+} }
  resources :repositories, only: %i[index show], param: :key, format: false, constraints: { key: %r{[^/]+} }
  # The landing page loads the text of an advisory, and the entries of a changelog, from these pages.
  resources :advisories, only: :show
  resources :changelogs, only: :show
  # The old address of the package page, for links and bookmarks.
  get "packages/:name", to: redirect { |params, request| [ "/#{params[:name]}", request.query_string.presence ].compact.join("?") },
    format: false, constraints: { name: %r{[^/]+} }

  namespace :api do
    namespace :v1 do
      resources :packages, only: %i[index show], param: :name, format: false,
        constraints: { name: %r{[^/]+} }, defaults: { format: :json }
    end
  end

  # The package page at the top level. It comes last, so that the paths above win:
  # a package with the name of one of them, such as stats, has no page.
  get ":name" => "packages#show", as: :package, format: false, constraints: { name: %r{[^/]+} }
end
