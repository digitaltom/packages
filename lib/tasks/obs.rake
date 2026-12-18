namespace :obs do
  desc "List the devel projects of the packages in an OBS project, default openSUSE:Factory, as in obs:devel_projects[openSUSE:Factory]. " \
    "Needs OBS_USERNAME and OBS_PASSWORD. OBS_API_URL defaults to https://api.opensuse.org."
  task :devel_projects, [ :project ] do |_task, args|
    require "net/http"
    require "nokogiri"
    username, password = ENV.values_at("OBS_USERNAME", "OBS_PASSWORD")
    abort "Set OBS_USERNAME and OBS_PASSWORD. The OBS API needs a login, also to read." if username.blank? || password.blank?
    project = args[:project].presence || "openSUSE:Factory"

    # One search returns the meta of every package in the project, with its <devel project="..."/>.
    uri = URI("#{ENV.fetch("OBS_API_URL", "https://api.opensuse.org")}/search/package")
    uri.query = URI.encode_www_form(match: "@project='#{project}'")
    request = Net::HTTP::Get.new(uri)
    request.basic_auth(username, password)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 15, read_timeout: 300) { it.request(request) }
    abort "GET #{uri} returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    puts Nokogiri::XML(response.body).xpath("//package/devel/@project").map(&:value).uniq.sort
  end
end
