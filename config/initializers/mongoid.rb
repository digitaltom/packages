Mongoid.configure do
  target_version = "9.1"

  # Load Mongoid behavior defaults. This automatically sets
  # features flags (refer to documentation)
  config.load_defaults target_version

  # It is recommended to use config/mongoid.yml for most Mongoid-related
  # configuration, whenever possible, but if you prefer, you can set
  # configuration values here, instead:
  #
  #   config.log_level = :debug
  #
  # Note that the settings in config/mongoid.yml always take precedence,
  # whatever else is set here.
end

# Enable Mongo driver query cache for Rack
# Rails.application.config.middleware.use(Mongo::QueryCache::Middleware)

# Enable Mongo driver query cache for ActiveJob
# ActiveSupport.on_load(:active_job) do
#   include Mongo::QueryCache::Middleware::ActiveJob
# end

# Mongoid keeps the update time of a document in cache_version, not in
# cache_key, and has no cache_key_with_version. Without this method, Rails
# builds ETags from cache_key alone, so an ETag does not change when the
# document changes.
Mongoid::Cacheable.module_eval do
  def cache_key_with_version
    [ cache_key, cache_version ].compact.join("-")
  end
end
