Rails.application.routes.draw do
  # Returns 200 if the app boots, for load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"
  # Lets browsers add the search as a search engine. The layout links it.
  get "opensearch.xml" => "home#opensearch", as: :opensearch, format: false, defaults: { format: :xml }
  # Keys and package names can contain dots, such as leap-16.0 or python3.13, so these routes take no format.
  resources :distributions, only: %i[index show], param: :key, format: false, constraints: { key: %r{[^/]+} }
  resources :repositories, only: %i[index show], param: :key, format: false, constraints: { key: %r{[^/]+} }
  resources :packages, only: :show, param: :name, format: false, constraints: { name: %r{[^/]+} }

  namespace :api do
    namespace :v1 do
      resources :packages, only: %i[index show], param: :name, format: false,
        constraints: { name: %r{[^/]+} }, defaults: { format: :json }
    end
  end
end
