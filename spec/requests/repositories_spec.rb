require "rails_helper"

RSpec.describe "Repositories" do
  it "shows the status of each repository in a Turbo Frame" do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", status: "ok", repomd_checksum: "a", package_count: 52_890)
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")

    get repositories_path

    expect(response.body).to include('<turbo-frame id="repositories" target="_top">', "tumbleweed-oss", "unknown", "52,890")
  end

  it "shows no status pill for a repository that is up to date" do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", status: "ok", repomd_checksum: "a")
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(checksum: "a", published_at: nil, files: {}))

    get repositories_path

    expect(response.body).to include("tumbleweed-oss")
    expect(response.body).not_to include(%(class="status))
  end

  it "groups the repositories by distribution, in the order of the distributions" do
    distribution("tumbleweed")
    distribution("leap-16.0").update!(position: 1)
    Repository.create!(key: "aaa-leap", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap")
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw")
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")

    get repositories_path

    order = [ "openSUSE Tumbleweed", "tumbleweed-oss", "openSUSE Leap 16.0", "aaa-leap" ].map { response.body.index(it) }
    expect(order).to eq(order.sort)

    get repositories_path(distro: "leap-16.0")

    expect(response.body).not_to include("openSUSE Leap 16.0")
  end

  it "shows the official repositories of a distribution first, and the others in a separate block" do
    Repository.create!(key: "aaa-devel", distribution: distribution("leap-16.0"), project: "devel:tools", name: "16.0",
      base_url: "https://example.org/devel", tier: "devel")
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap")
    Repository.create!(key: "vscode", distribution: distribution("any"), project: "packages.microsoft.com", name: "vscode",
      base_url: "https://example.org/vscode", tier: "third-party")
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")

    get repositories_path(distro: "leap-16.0")

    order = [ "Official repositories", "leap-oss", "Other repositories", "aaa-devel", "vscode" ].map { response.body.index(it) }
    expect(order).to eq(order.sort)
    expect(response.body.scan("Other repositories").size).to eq(1)
  end

  it "shows the error of a failed import in the status" do
    Repository.create!(key: "leap-16.0-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", status: "failed", error: "Repodata::Error: GET returned 404")
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")

    get repositories_path

    expect(response.body).to include("failed", "Repodata::Error: GET returned 404")
    expect(response.body).not_to include("<th>Error</th>")
  end
end
