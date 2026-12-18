require "capybara/cuprite"

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :cuprite, screen_size: [ 1400, 1000 ], options: {
      js_errors: true,
      headless: ENV["HEADLESS"] != "false",
      process_timeout: 30,
      # Chrome cannot start its own sandbox in most CI containers.
      browser_options: ENV["CI"] ? { "no-sandbox" => nil } : {}
    }
  end
end
