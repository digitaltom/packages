source "https://rubygems.org"

# Framework
gem "rails", ">= 8.1.4.1"
gem "puma", ">= 5.0"
gem "thruster", require: false
gem "bootsnap", require: false

# Frontend
gem "propshaft"
gem "importmap-rails"
gem "turbo-rails"
gem "stimulus-rails"
gem "haml-rails"

# Storage and jobs
gem "mongoid"
gem "redis"
gem "sidekiq"
gem "sidekiq-cron"
gem "zstd-ruby"

group :development, :test do
  gem "dotenv"
  gem "debug", require: "debug/prelude"
  gem "rspec-rails"
  gem "bundler-audit", require: false
  gem "brakeman", require: false
  gem "rubocop-rails-omakase", require: false
end

group :development do
  gem "web-console"
end

group :test do
  gem "cuprite"
end
