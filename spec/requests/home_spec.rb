require "rails_helper"

RSpec.describe "Home page" do
  it "renders search results without JavaScript" do
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim")

    expect(response.body).to include("1 package", "Vi IMproved")
  end

  it "offers no choice of all distributions or architectures, and selects the first distribution and x86_64" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Distribution.create!(key: "leap-16.0", name: "openSUSE Leap 16.0", position: 1)
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])

    get root_path(distro: "", arch: "")

    expect(response.body).to match(%r{Search across\s*<a href="/distributions">2 distributions</a>\s*and 1 repository})
    expect(response.body.scan(/<option[^>]*value="([^"]+)">\1</).flatten).to eq(%w[aarch64 ppc64le s390x x86_64])
    expect(response.body).not_to include("All distributions", "All architectures")
    expect(response.body).to include('<option selected="selected" value="tumbleweed">', '<option selected="selected" value="x86_64">')
  end

  it "remembers the selected distribution and architecture" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", arches: %w[x86_64])

    get root_path(distro: "leap-16.0", arch: "aarch64")
    get root_path, headers: { "User-Agent" => linux_firefox("x86_64") }

    expect(response.body).to include('<option selected="selected" value="leap-16.0">', '<option selected="selected" value="aarch64">')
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

    expect(response.body).to include(%(href="/packages/vim?arch=x86_64&amp;distro=tumbleweed"), %(href="/packages/vim"))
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

  it "shows the newest build of the selected distribution and architecture" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Distribution.create!(key: "leap-16.0", name: "openSUSE Leap 16.0", position: 1)
    Repository.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])
    Package.create!(name: "vim", builds: [
      { repo: "leap", distro: "leap-16.0", arch: "x86_64", version: "9.1", release: "2", build_time: 2.days.ago },
      { repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "9.1", release: "1", build_time: 3.days.ago },
      { repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "9.2", release: "1", build_time: 2.days.ago },
      { repo: "tw", distro: "tumbleweed", arch: "aarch64", version: "9.3", release: "1", build_time: 1.day.ago }
    ])

    get root_path(q: "vim", distro: "tumbleweed", arch: "x86_64")

    expect(response.body).to include("<dd>9.2-1</dd>", "Install on openSUSE Tumbleweed")
    expect(response.body).not_to include("9.1-", "9.3-")
  end

  it "marks the words of the search in the names and summaries of the results" do
    Package.create!(name: "vim-data", summary: "Runtime files for Vim <b>", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim files")

    expect(response.body).to include("<strong><mark>vim</mark>-data</strong>",
      "Runtime <mark>files</mark> for <mark>Vim</mark> &lt;b&gt;")
  end

  it "shows the selected package in the detail pane, else the first result" do
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])
    Package.create!(name: "vim-data", summary: "Runtime files", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim")

    expect(response.body).to include("sudo zypper install vim<", %(href="/?pkg=vim-data&amp;q=vim"))
    expect(response.body).to match(%r{<a aria-current="true" [^>]*href="/\?pkg=vim&amp;q=vim"})

    get root_path(q: "vim", pkg: "vim-data")

    expect(response.body).to include("sudo zypper install vim-data")
    expect(response.body).to match(%r{<a aria-current="true" [^>]*href="/\?pkg=vim-data&amp;q=vim"})
  end

  it "renders only the detail pane, without a search, for a click in the result list" do
    Package.create!(name: "vim-data", summary: "Runtime files", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])
    get root_path(q: "vim")
    expect(PackageSearch).not_to receive(:new)

    get root_path(q: "vim", pkg: "vim-data"), headers: { "Turbo-Frame" => "package" }

    expect(response.body).to start_with(%(<turbo-frame id="package">))
      .and include("sudo zypper install vim-data<", "><mark>vim</mark>-data</a></h2>")
    expect(response.body).not_to include("packages match")

    get distributions_path

    expect(response.body).to include(%(<a href="/?pkg=vim-data&amp;q=vim">))
  end

  it "adds the devel repository to the install command if no official repository has the package" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw")
    Repository.create!(key: "devel-tools", distribution: distribution("tumbleweed"), project: "devel:tools", name: "openSUSE_Tumbleweed",
      base_url: "https://example.org/devel-tools", tier: "devel")
    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64", tier: "official" },
      { repo: "devel-tools", distro: "tumbleweed", arch: "x86_64", tier: "devel" } ])
    Package.create!(name: "gdb-next", builds: [ { repo: "devel-tools", distro: "tumbleweed", arch: "x86_64", tier: "devel" } ])

    get root_path(q: "vim")
    expect(response.body).to include(">sudo zypper install vim<")

    get root_path(q: "gdb-next")
    expect(response.body).to include(">sudo zypper addrepo --refresh https://example.org/devel-tools devel-tools\nsudo zypper install gdb-next<")
  end

  it "links back to the last search from the other pages" do
    Package.create!(name: "vim", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])
    Package.create!(name: "vim-data", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get distributions_path
    expect(response.body).to include(%(<a href="/">))

    get root_path(q: "vim", pkg: "vim-data")
    get distributions_path

    expect(response.body).to include(%(<a href="/?pkg=vim-data&amp;q=vim">), "› “vim”")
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
