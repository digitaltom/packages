require "rails_helper"

RSpec.describe "API v1 packages" do
  before do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://origin.example.org/tw", public_url: "https://mirror.example.org/tw")
    Package.create!(name: "python3.13-requests", summary: "HTTP library", license: "Apache-2.0", builds: [
      { name: "python3.13-requests", repo: "tw-oss", distro: "tumbleweed", arch: "noarch", version: "2.32.3", release: "1.2",
        tier: "official", build_time: Time.utc(2026, 12, 1), location: "noarch/python3.13-requests-2.32.3-1.2.noarch.rpm" }
    ])
  end

  it "searches packages" do
    get "/api/v1/packages", params: { q: "requests" }

    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to include("public")
    expect(response.parsed_body).to include("query" => "requests", "total" => 1, "page" => 1)
    expect(response.parsed_body["packages"]).to eq([ {
      "name" => "python3.13-requests", "summary" => "HTTP library", "distros" => [ "tumbleweed" ],
      "url" => "http://www.example.com/api/v1/packages/python3.13-requests"
    } ])
  end

  it "lists all packages without a query" do
    get "/api/v1/packages", params: { distro: "tumbleweed" }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include("query" => "", "total" => 1)
  end

  it "shows a package with a dot in its name" do
    get "/api/v1/packages/Python3.13-Requests"

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include("name" => "python3.13-requests", "license" => "Apache-2.0")
    expect(response.parsed_body["builds"]).to eq([ {
      "name" => "python3.13-requests", "distro" => "tumbleweed", "repo" => "tw-oss",
      "repo_url" => "https://mirror.example.org/tw", "arch" => "noarch", "epoch" => 0,
      "version" => "2.32.3-1.2", "tier" => "official", "build_time" => "2026-12-01T00:00:00Z",
      "download_url" => "https://mirror.example.org/tw/noarch/python3.13-requests-2.32.3-1.2.noarch.rpm"
    } ])
  end

  it "answers a conditional request with 304" do
    get "/api/v1/packages/python3.13-requests"
    get "/api/v1/packages/python3.13-requests", headers: { "If-None-Match" => response.headers["ETag"] }

    expect(response).to have_http_status(:not_modified)
  end

  it "changes the ETag when the public URL of a repository changes" do
    get "/api/v1/packages/python3.13-requests"
    etag = response.headers["ETag"]
    Repository.find_by(key: "tw-oss").update!(public_url: "https://other.example.org/tw")

    get "/api/v1/packages/python3.13-requests", headers: { "If-None-Match" => etag }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["builds"].first["repo_url"]).to eq("https://other.example.org/tw")
  end

  it "returns 404 for an unknown package" do
    get "/api/v1/packages/nope"

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body).to eq("error" => "package not found")
  end
end
