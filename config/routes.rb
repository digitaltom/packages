Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Defines the root path route ("/")
  root "home#show"
  # Keys and package names can contain dots, such as leap-16.0 or python3.13, so these routes take no format.
  resources :distributions, only: %i[index show], param: :key, format: false, constraints: { key: %r{[^/]+} }
  resources :repositories, only: %i[index show], param: :key, format: false, constraints: { key: %r{[^/]+} }
  resources :packages, only: :show, param: :name, format: false, constraints: { name: %r{[^/]+} }

  namespace :api do
    namespace :v1 do
      # Package names can contain dots, such as python3.13, so the route takes no format.
      resources :packages, only: %i[index show], param: :name, format: false,
        constraints: { name: %r{[^/]+} }, defaults: { format: :json }
    end
  end
end
