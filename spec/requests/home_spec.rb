require "rails_helper"

RSpec.describe "Home page" do
  it "renders search results without JavaScript" do
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim")

    expect(response.body).to include("1 package", "Vi IMproved")
  end

  it "shows the versions under the distribution names, in the configured order" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Distribution.create!(key: "leap-16.0", name: "openSUSE Leap 16.0", position: 1)
    Package.create!(name: "vim", builds: [ { repo: "leap", distro: "leap-16.0", arch: "x86_64", version: "9.1", release: "2" },
      { repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "9.2", release: "1" } ])

    get root_path(q: "vim")

    expect(response.body).to include('<option value="leap-16.0">openSUSE Leap 16.0</option>')
    versions = response.body.scan(%r{<span class="distro"><a [^>]*>([^<]+)</a></span>\s*([^<\s]+)})
    expect(versions).to eq([ [ "openSUSE Tumbleweed", "9.2" ], [ "openSUSE Leap 16.0", "9.1" ] ])
  end

  it "remembers the selected distribution and architecture, also the choice of all" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])

    get root_path(distro: "tumbleweed", arch: "aarch64")
    get root_path

    expect(response.body).to include('<option selected="selected" value="tumbleweed">', '<option selected="selected" value="aarch64">')

    get root_path(distro: "", arch: "")
    get root_path, headers: { "User-Agent" => linux_firefox("x86_64") }

    expect(response.body).not_to include('selected="selected"')
  end

  it "selects the architecture of a Linux client when nothing is remembered" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])

    get root_path, headers: { "User-Agent" => linux_firefox("aarch64") }

    expect(response.body).to include('<option selected="selected" value="aarch64">')
  end

  it "links the results to the package page with the selected filters" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[x86_64])
    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim", distro: "tumbleweed", arch: "x86_64")

    expect(response.body).to include(%(href="/packages/vim?arch=x86_64&amp;distro=tumbleweed"))

    get root_path(q: "vim", distro: "", arch: "")

    expect(response.body).to include(%(href="/packages/vim"))
  end

  it "links each version in the results to its RPM file" do
    Repository.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://origin.example.org/tw", public_url: "https://mirror.example.org/tw")
    Package.create!(name: "vim", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "9.2", release: "1",
      location: "x86_64/vim-9.2-1.x86_64.rpm" } ])

    get root_path(q: "vim")

    expect(response.body).to include(%(href="https://mirror.example.org/tw/x86_64/vim-9.2-1.x86_64.rpm"),
      %(aria-label="Download vim-9.2-1.x86_64.rpm"))
  end

  it "shows only the versions of the selected distribution and architecture" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Distribution.create!(key: "leap-16.0", name: "openSUSE Leap 16.0", position: 1)
    Repository.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])
    Package.create!(name: "vim", builds: [
      { repo: "leap", distro: "leap-16.0", arch: "x86_64", version: "9.1", release: "2", build_time: 2.days.ago },
      { repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "9.2", release: "1", build_time: 2.days.ago },
      { repo: "tw", distro: "tumbleweed", arch: "aarch64", version: "9.3", release: "1", build_time: 1.day.ago }
    ])

    get root_path(q: "vim", distro: "tumbleweed", arch: "x86_64")

    versions = response.body.scan(%r{<span class="distro"><a [^>]*>([^<]+)</a></span>\s*([^<\s]+)})
    expect(versions).to eq([ [ "openSUSE Tumbleweed", "9.2" ] ])
  end

  it "lists all packages for an empty search, but none on the first visit" do
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "")
    expect(response.body).to include("1 package", "Vi IMproved")

    get root_path
    expect(response.body).not_to include("Vi IMproved")
  end

  it "says when nothing matches" do
    get root_path(q: "nothing-like-this")

    expect(response.body).to include("No packages match")
  end

  def linux_firefox(arch) = "Mozilla/5.0 (X11; Linux #{arch}; rv:140.0) Gecko/20100101 Firefox/140.0"
end
