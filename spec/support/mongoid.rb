RSpec.configure do |config|
  # The $text search and the unique name_key need the indexes.
  config.before(:suite) do
    Rails.application.eager_load!
    Mongoid::Tasks::Database.create_indexes
  end

  # Deletes the documents but keeps the collections and their indexes.
  config.before { Mongoid.truncate! }
end
