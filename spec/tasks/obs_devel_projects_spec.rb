require "rails_helper"
require "rake"

RSpec.describe "obs:devel_projects" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  around do |example|
    saved = ENV.to_h.slice("OBS_USERNAME", "OBS_PASSWORD", "OBS_API_URL")
    ENV.update("OBS_USERNAME" => "user", "OBS_PASSWORD" => "secret")
    ENV.delete("OBS_API_URL")
    example.run
  ensure
    %w[OBS_USERNAME OBS_PASSWORD OBS_API_URL].each { ENV.delete(it) }
    ENV.update(saved)
  end

  def run(*args)
    Rake::Task["obs:devel_projects"].execute(Rake::TaskArguments.new([ :project ], args))
  end

  it "prints each devel project once, sorted" do
    body = <<~XML
      <collection>
        <package name="vim" project="openSUSE:Factory"><devel project="editors" package="vim"/></package>
        <package name="emacs" project="openSUSE:Factory"><devel project="editors" package="emacs"/></package>
        <package name="bash" project="openSUSE:Factory"><devel project="Base:System" package="bash"/></package>
        <package name="aaa_base" project="openSUSE:Factory"/>
      </collection>
    XML
    response = Net::HTTPOK.new("1.1", "200", "OK")
    allow(response).to receive(:body).and_return(body)
    request = nil
    allow(Net::HTTP).to receive(:start).with("api.opensuse.org", 443, hash_including(use_ssl: true)) do |&block|
      http = double
      allow(http).to receive(:request) { request = it; response }
      block.call(http)
    end

    expect { run }.to output("Base:System\neditors\n").to_stdout
    expect(request.path).to eq("/search/package?match=%40project%3D%27openSUSE%3AFactory%27")
    expect(request["Authorization"]).to eq("Basic #{Base64.strict_encode64("user:secret")}")
  end

  it "stops when the OBS returns an error" do
    allow(Net::HTTP).to receive(:start).and_return(Net::HTTPUnauthorized.new("1.1", "401", "Unauthorized"))

    expect { run("home:user") }.to raise_error(SystemExit).and output(/match=%40project%3D%27home%3Auser%27 returned 401/).to_stderr
  end

  it "stops without credentials" do
    ENV.delete("OBS_PASSWORD")

    expect { run }.to raise_error(SystemExit).and output(/Set OBS_USERNAME and OBS_PASSWORD/).to_stderr
  end
end
