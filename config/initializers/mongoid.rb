Mongoid.configure do
  config.load_defaults "9.1"
end

# Mongoid keeps the update time of a document in cache_version, not in
# cache_key, and has no cache_key_with_version. Without this method, Rails
# builds ETags from cache_key alone, so an ETag does not change when the
# document changes.
Mongoid::Cacheable.module_eval do
  def cache_key_with_version
    [ cache_key, cache_version ].compact.join("-")
  end
end
