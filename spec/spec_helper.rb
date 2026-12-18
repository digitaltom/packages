# A run of all spec files fails unless it runs every line of app/ and lib/.
# ponytail: line coverage of Ruby only, not branches or HAML. Use SimpleCov if branch coverage matters.
require "coverage"
Coverage.start(lines: true)
at_exit do
  next unless RSpec.configuration.files_to_run.size == Dir[File.join(__dir__, "**/*_spec.rb")].size

  root = File.expand_path("..", __dir__)
  result = Coverage.result
  missing = Dir[File.join(root, "{app,lib}/**/*.{rb,rake}")].sort.flat_map do |file|
    name = file.delete_prefix("#{root}/")
    lines = result.dig(file, :lines) or next [ "#{name}: never loaded" ]
    lines.each_index.select { lines[it]&.zero? }.map { "#{name}:#{it + 1}" }
  end
  next if missing.empty?

  warn "", "Not covered by the specs:", *missing
  exit 1
end

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
end
