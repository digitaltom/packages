require "rails_helper"

RSpec.describe "Home page" do
  it "renders search results without JavaScript" do
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim")

    expect(response.body).to include(%(1<span class="unit"> package</span>), "Vi IMproved")
  end

  it "shows 50 results on a page" do
    51.times { Package.create!(name: format("vim-plugin-%02d", it), builds: [ { repo: "tw", distro: "tumbleweed", arch: "noarch" } ]) }

    get root_path(q: "vim")

    expect(response.body.scan(%(data-action="selection#pick")).size).to eq(50)
    expect(response.body).to include("Page 1 of 2")
  end

  it "searches all distributions on x86_64 by default, and lets the detail pane choose the distribution" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Distribution.create!(key: "leap-16.0", name: "openSUSE Leap 16.0", position: 1)
    Distribution.create!(key: "any", name: "any openSUSE", position: 2)
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])
    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim", distro: "", arch: "")

    expect(response.body).to match(%r{<span class="wide">Search across</span>\s*<a href="/distributions">2 distributions</a>\s*and 1 repository})
    expect(response.body).to match(%r{<select aria-label="Distribution" name="distro" id="distro"><option value="">All distributions</option>})
    expect(response.body).to match(%r{<h3>Install on</h3>\s*<select aria-label="Distribution" name="install"})
    expect(response.body.scan(/<option[^>]*value="([^"]+)">\1</).flatten).to eq(%w[aarch64 ppc64le s390x x86_64])
    expect(response.body).not_to include("All architectures")
    expect(response.body).to include('<option selected="selected" value="tumbleweed">', '<option selected="selected" value="x86_64">')
    expect(response.body).to include('<option disabled="disabled" value="leap-16.0">')
    expect(response.body).not_to include("any openSUSE")
  end

  it "offers any openSUSE if the package has a build there" do
    Distribution.create!(key: "any", name: "any openSUSE", position: 1)
    Package.create!(name: "code", builds: [ { repo: "vscode", distro: "any", arch: "x86_64" } ])

    get root_path(q: "code")

    expect(response.body).to include('<option selected="selected" value="any">any openSUSE</option>')
  end

  it "remembers the selected distribution and architecture" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", arches: %w[x86_64])

    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64" },
      { repo: "leap-oss", distro: "leap-16.0", arch: "aarch64" } ])

    get root_path(distro: "leap-16.0", arch: "aarch64")
    get root_path(q: "vim"), headers: { "User-Agent" => linux_firefox("x86_64") }

    expect(response.body).to include('<option selected="selected" value="leap-16.0">', '<option selected="selected" value="aarch64">')
  end

  it "selects the architecture of a Linux client when nothing is remembered" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])

    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "aarch64" } ])

    get root_path(q: "vim"), headers: { "User-Agent" => linux_firefox("aarch64") }

    expect(response.body).to include('<option selected="selected" value="aarch64">')
  end

  it "links the results to the package page with the selected filters" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[x86_64])
    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim", distro: "tumbleweed", arch: "x86_64")

    expect(response.body).to include(%(href="/vim?arch=x86_64&amp;distro=tumbleweed"))
    expect(response.body).not_to include("All distributions and architectures")
  end

  it "links each version in the results to its RPM file" do
    Repository.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://origin.example.org/tw", public_url: "https://mirror.example.org/tw")
    Package.create!(name: "vim", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "9.2", release: "1",
      location: "x86_64/vim-9.2-1.x86_64.rpm", package_size: 3_621_834, tier: "devel" } ])

    get root_path(q: "vim")

    expect(response.body).to include(%(href="https://mirror.example.org/tw/x86_64/vim-9.2-1.x86_64.rpm"),
      %(aria-label="Download vim-9.2-1.x86_64.rpm"), ">vim-9.2-1.x86_64.rpm</a>", %(<span class="size">3.45 MB</span>), %(<span class="badge devel" title="This repository is not officially supported by openSUSE.">devel</span>),
      %(<p class="note">This repository is not officially supported by openSUSE.</p>))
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

    expect(response.body).to include("<dd>\n9.2-1\n", '<option selected="selected" value="tumbleweed">openSUSE Tumbleweed</option>')
    expect(response.body).not_to include("9.1-", "9.3-")
  end

  it "shows the official build, not a newer build of a devel project" do
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap")
    Repository.create!(key: "leap-mail", distribution: distribution("leap-16.0"), project: "server:mail", name: "16.0",
      base_url: "https://example.org/mail", tier: "devel")
    Package.create!(name: "mutt", builds: [
      { repo: "leap-oss", distro: "leap-16.0", arch: "x86_64", version: "2.2", release: "1", build_time: 30.days.ago, tier: "official" },
      { repo: "leap-mail", distro: "leap-16.0", arch: "x86_64", version: "2.3", release: "1", build_time: 1.day.ago, tier: "devel" }
    ])

    get root_path(q: "mutt", distro: "leap-16.0", arch: "x86_64")

    expect(response.body).to include("<dd>\n2.2-1\n", %(href="/repositories/leap-oss"), "sudo zypper install mutt")
    expect(response.body).not_to include("2.3-1", "addrepo")
  end

  it "filters the search by the distribution and architecture of the search form" do
    distribution("tumbleweed")
    distribution("leap-16.0")
    Package.create!(name: "vim", builds: [ { repo: "leap", distro: "leap-16.0", arch: "x86_64" },
      { repo: "tw", distro: "tumbleweed", arch: "aarch64" } ])

    get root_path(q: "vim", distro: "leap-16.0", arch: "aarch64")
    expect(response.body).to include("No packages match")
    expect(cookies[:distro]).to eq("leap-16.0")
    expect(cookies[:arch]).to eq("aarch64")

    get root_path(q: "vim", distro: "tumbleweed")
    expect(response.body).to match(%r{<span class="count" id="result-count">1<span class="unit"> package</span></span>})
      .and include('<option selected="selected" value="tumbleweed">', '<option selected="selected" value="aarch64">')
    expect(response.body).not_to include("Install on")

    get root_path(q: "vim", distro: "", arch: "x86_64")
    expect(response.body).to include("Install on", '<option selected="selected" value="leap-16.0">', '<option disabled="disabled" value="tumbleweed">')

    get root_path(q: "vim", page: "1", pkg: "vim", install: "tumbleweed", arch: "aarch64"), headers: { "Turbo-Frame" => "package" }
    expect(response.body).to start_with(%(<turbo-frame id="package">))
      .and include('<option selected="selected" value="tumbleweed">', '<option disabled="disabled" value="leap-16.0">')
    expect(cookies[:install]).to eq("tumbleweed")
  end

  it "says when a package has no build for a listed distribution and architecture" do
    distribution("tumbleweed")
    Package.create!(name: "vim", builds: [ { repo: "leap", distro: "leap-15.6", arch: "x86_64" } ])

    get root_path(q: "vim")

    expect(response.body).to include("No build for a listed distribution and architecture.")
    expect(response.body).not_to include("sudo zypper install", "Install on")
  end

  it "updates the count in the search field with a stream in the results frame" do
    Package.create!(name: "vim", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim"), headers: { "Turbo-Frame" => "results" }

    expect(response.body).to include(%(<turbo-stream action="update" target="result-count"><template>1<span class="unit"> package</span></template></turbo-stream>))
  end

  it "marks the words of the search in the names and summaries of the results" do
    Package.create!(name: "vim-data", summary: "Runtime files for Vim <b>", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim files")

    expect(response.body).to include("<strong><mark>vim</mark>-data</strong>",
      "Runtime <mark>files</mark> for <mark>Vim</mark> &lt;b&gt;")
  end

  it "shows the selected package in the detail pane, else the first result" do
    distribution("tumbleweed")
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
    distribution("tumbleweed")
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

  it "adds the devel or third-party repository to the install command if no official repository has the package" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw")
    Repository.create!(key: "devel-tools", distribution: distribution("tumbleweed"), project: "devel:tools", name: "openSUSE_Tumbleweed",
      base_url: "https://example.org/devel-tools", tier: "devel")
    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64", tier: "official" },
      { repo: "devel-tools", distro: "tumbleweed", arch: "x86_64", tier: "devel" } ])
    Package.create!(name: "gdb-next", builds: [ { repo: "devel-tools", distro: "tumbleweed", arch: "x86_64", tier: "devel" } ])

    get root_path(q: "vim")
    expect(response.body).to include(">sudo zypper install vim<", %(<span class="badge official">official</span>),
      %(<p class="details-link"><a data-turbo-frame="_top" href="/vim?arch=x86_64&amp;distro=tumbleweed">All details and versions of this package<svg))
    expect(response.body).not_to include("not officially supported")

    get root_path(q: "gdb-next")
    expect(response.body).to include(">sudo zypper addrepo --refresh https://example.org/devel-tools devel-tools\nsudo zypper install gdb-next<")

    Repository.create!(key: "tumbleweed-packman", distribution: distribution("tumbleweed"), project: "Packman", name: "openSUSE_Tumbleweed",
      base_url: "https://example.org/packman", tier: "third-party")
    Package.create!(name: "ffmpeg-7", builds: [ { repo: "tumbleweed-packman", distro: "tumbleweed", arch: "x86_64", tier: "third-party" } ])
    get root_path(q: "ffmpeg-7")
    expect(response.body).to include(">sudo zypper addrepo --refresh https://example.org/packman tumbleweed-packman\nsudo zypper install ffmpeg-7<")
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

  it "shows the landing page with the latest updates without a search term" do
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "leap", distro: "leap-16.0", arch: "aarch64",
      version: "9.2", release: "1", source_rpm: "vim-9.2-1.src.rpm" } ])
    Changelog.create!(repo: "leap", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Fix bsc#1" } ])
    Repository.create!(key: "leap", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss", base_url: "https://example.org/leap")
    Advisory.create!(repo: "leap", advisory_id: "openSUSE-SU-2026:0001-1", severity: "critical", title: "Security update for vim",
      description: "This update for vim fixes the following issues:\n\n- Update to 9.2:\n  * CVE-2026-1: crash",
      references: [ { "type" => "cve", "id" => "CVE-2026-1" }, { "type" => "cve", "id" => "CVE-2026-2" },
        { "type" => "bugzilla", "id" => "1" }, { "type" => "bugzilla", "id" => "1" }, { "type" => "bugzilla", "id" => "2" },
        { "type" => "bugzilla", "id" => "3" } ],
      issued_at: 2.days.ago, packages: [ { "name" => "vim", "arch" => "aarch64", "version" => "9.2", "release" => "1" }, { "name" => "vim-data" } ])
    Advisory.create!(repo: "leap", advisory_id: "openSUSE-RU-2026:0002-1", title: "Recommended update for curl", issued_at: 1.day.ago)
    Advisory.create!(repo: "leap", advisory_id: "no-date", title: "Undated update")
    Advisory.create!(repo: "leap", advisory_id: "long", title: "Recommended update for #{"x" * 80}", issued_at: 4.days.ago, packages: [ { "name" => "x" } ])
    # Tumbleweed lists new versions, not advisories. An advisory of a repository that is gone has no distribution.
    Repository.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss", base_url: "https://example.org/tw")
    Advisory.create!(repo: "tw", advisory_id: "tw-1", title: "Tumbleweed test update", issued_at: 1.day.ago)
    Advisory.create!(repo: "gone", advisory_id: "gone-1", title: "Gone update", issued_at: 1.day.ago)
    Advisory.create!(repo: "leap", advisory_id: "openSUSE-RU-2026:0003-1", title: "Recommended update for nano-doc",
      issued_at: 3.days.ago, packages: [ { "name" => "nano-doc", "arch" => "noarch" } ])

    [ root_path, root_path(q: " ") ].each do |path|
      get path

      expect(response.body).to include("Latest updates", %(<a data-turbo-frame="_top" href="/?arch=aarch64&amp;distro=leap-16.0&amp;pkg=vim&amp;q=vim">Security update for vim</a>),
        %(<span class="badge critical">critical</span>), %(<span class="fixes">(Fixes 2 CVEs, 1 bug)</span>\n<span class="badge critical">),
        %(openSUSE Leap 16.0 · 2<span class="unit"> packages</span> ·),
        %(href="/?distro=leap-16.0&amp;pkg=nano-doc&amp;q=nano-doc">Recommended update for nano-doc</a>), "<summary>Changelog</summary>")
      vim = Advisory.find_by(advisory_id: "openSUSE-SU-2026:0001-1")
      changelog = Changelog.find_by(source_rpm: "vim-9.2-1.src.rpm")
      expect(response.body).to include(%(<turbo-frame loading="lazy" id="text_advisory_#{vim.id}" src="/advisories/#{vim.id}" target="_top">),
        %(<turbo-frame loading="lazy" id="changelog_#{changelog.id}" src="/changelogs/#{changelog.id}" target="_top">))
      expect(response.body.scan("<summary>Changelog</summary>").size).to eq(1)
      expect(response.body.scan("<summary>Patch advisory</summary>").size).to eq(1)
      expect(response.body).to include(%(title="Recommended update for #{"x" * 80}"), %(>Recommended update for #{"x" * 54}...</a>))
      expect(response.body.index("Recommended update for curl")).to be < response.body.index("Security update for vim")
      # The page loads the advisory text and the changelog when their toggles open.
      expect(response.body).not_to include("CVE-2026-1: crash", "Fix bsc#1", "Vi IMproved", "Undated update", "Tumbleweed test update", "Gone update", "1 package", "> package<", %(pkg=&amp;q="))
    end
  end

  it "shows an advisory with its text and a lazy changelog, and only the text for the frame of the landing page" do
    Repository.create!(key: "leap", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss", base_url: "https://example.org/leap")
    Package.create!(name: "vim", builds: [ { repo: "leap", distro: "leap-16.0", arch: "aarch64", version: "9.2", release: "1", source_rpm: "vim-9.2-1.src.rpm" } ])
    Changelog.create!(repo: "leap", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Fix bsc#1" } ])
    vim = Advisory.create!(repo: "leap", advisory_id: "openSUSE-SU-2026:0001-1", severity: "critical", title: "Security update for vim",
      description: "* CVE-2026-1: crash", references: [ { "type" => "cve", "id" => "CVE-2026-1" } ], issued_at: 2.days.ago,
      packages: [ { "name" => "vim", "arch" => "aarch64", "version" => "9.2", "release" => "1" } ])
    curl = Advisory.create!(repo: "leap", advisory_id: "openSUSE-RU-2026:0002-1", title: "Recommended update for curl")

    get advisory_path(vim)
    expect(response.body).to include("<h1>Security update for vim</h1>", %(<span class="badge critical">critical</span>), "Fixes 1 CVE",
      "openSUSE-SU-2026:0001-1 · openSUSE Leap 16.0", %(href="/?arch=aarch64&amp;distro=leap-16.0&amp;pkg=vim&amp;q=vim"),
      %(<turbo-frame id="text_advisory_#{vim.id}" target="_top">),
      %(* <a target="_blank" rel="nofollow noopener" href="https://www.suse.com/security/cve/CVE-2026-1/">CVE-2026-1</a>: crash),
      %(src="/changelogs/#{Changelog.first.id}"))

    get advisory_path(vim), headers: { "Turbo-Frame" => "text_advisory_#{vim.id}" }
    expect(response.body).to include("CVE-2026-1</a>: crash")
    expect(response.body).not_to include("<h1>", "/changelogs/")

    get advisory_path(curl)
    expect(response.body).to include("No advisory text.")
    expect(response.body).not_to include("Changelog")

    get advisory_path("unknown")
    expect(response).to have_http_status(:not_found)
  end

  it "shows the entries of a changelog in the frame that the changelog toggles load" do
    changelog = Changelog.create!(repo: "tw", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Fix bsc#1" } ])

    get changelog_path(changelog)
    expect(response.body).to include(%(<turbo-frame id="changelog_#{changelog.id}" target="_top">), "Ann", ">bsc#1</a>")

    get changelog_path("unknown")
    expect(response).to have_http_status(:not_found)
  end

  it "shows the advisories of the selected distribution, or the new versions for Tumbleweed, and remembers the selection" do
    { "tw" => "tumbleweed", "leap" => "leap-16.0", "leap161" => "leap-16.1", "vscode" => "any" }
      .each { |key, distro| Repository.create!(key:, distribution: distribution(distro), project: key, name: key, base_url: "https://example.org/#{key}") }
    { "tw" => "tw-advisory", "leap" => "leap-advisory", "leap161" => "leap161-advisory" }
      .each { |repo, title| Advisory.create!(repo:, advisory_id: title, title:, issued_at: 1.day.ago) }
    { "tw-new" => "tw", "codium" => "vscode", "leap-new" => "leap" }.each do |name, repo|
      Package.create!(name:, builds: [ { name:, repo:, distro: Repository.find_by(key: repo).distro, arch: "x86_64", version: "2.0", version_changed_at: 1.hour.ago } ])
    end
    shows = ->(*shown) { expect(%w[tw-advisory leap-advisory leap161-advisory tw-new codium leap-new].select { response.body.include?(it) }).to eq(shown) }

    get root_path(updates: "leap-16.0")
    expect(response.body).to include(%(<option selected="selected" value="leap-16.0">))
    expect(response.body).not_to include(%(value="any"))
    shows.("leap-advisory")

    get root_path
    shows.("leap-advisory")

    get root_path(updates: "tumbleweed")
    shows.("tw-new", "codium")

    get root_path(updates: "")
    expect(response.body).to include(%(<option value="">All distributions</option>))
    shows.("leap-advisory", "leap161-advisory", "tw-new", "codium")
  end

  it "lists the new versions of Tumbleweed and the third-party repositories, one for each source package" do
    { "tw" => [ "tumbleweed", "official" ], "tw-devel" => [ "tumbleweed", "devel" ], "leap" => [ "leap-16.0", "official" ], "vscode" => [ "any", "third-party" ] }
      .each { |key, (distro, tier)| Repository.create!(key:, distribution: distribution(distro), project: key, name: key, base_url: "https://example.org/#{key}", tier:) }
    build = ->(name, repo, version, changed, source = "#{name}-#{version}-1.src.rpm") do
      distro = Repository.find_by(key: repo).distro
      Package.create!(name:, builds: [ { name:, repo:, distro:, arch: "x86_64", version:, release: "1", source_rpm: source, version_changed_at: changed } ])
    end
    build.("vim-data", "tw", "9.2", 1.hour.ago, "vim-9.2-1.src.rpm")
    build.("vim", "tw", "9.2", 1.hour.ago)
    build.("code", "vscode", "1.99", 2.hours.ago, nil)
    build.("devel-tool", "tw-devel", "2.0", 1.hour.ago)
    build.("leap-tool", "leap", "2.0", 1.hour.ago)
    build.("old-tool", "tw", "2.0", 8.days.ago)
    build.("rebuilt-tool", "tw", "2.0", nil)
    Changelog.create!(repo: "tw", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Update to 9.2" } ])

    get root_path

    expect(response.body).to include(%(href="/?arch=x86_64&amp;distro=tumbleweed&amp;pkg=vim&amp;q=vim">vim 9.2</a>),
      "openSUSE Tumbleweed ·", ">code 1.99</a>", "vscode ·", %(src="/changelogs/#{Changelog.first.id}"))
    expect(response.body).not_to include("- Update to 9.2")
    expect(response.body.index(">vim 9.2<")).to be < response.body.index(">code 1.99<")
    expect(response.body).not_to include("New versions", "vim-data 9.2", "devel-tool", "leap-tool", "old-tool", "rebuilt-tool")
  end

  it "lists only the newest version of a package in each repository, of the x86_64 build" do
    Repository.create!(key: "vscode", distribution: distribution("any"), project: "vscode", name: "vscode", base_url: "https://example.org/vscode", tier: "third-party")
    distribution("tumbleweed")
    builds = [ [ "1.9", "1", 3.days ], [ "1.10", "1", 2.days ], [ "1.10", "2", 1.day ] ].flat_map do |version, release, age|
      # The build for aarch64 finishes later.
      { "x86_64" => age, "aarch64" => age - 1.hour }.map do |arch, time|
        { name: "code", repo: "vscode", distro: "any", arch:, version:, release:, source_rpm: "code-#{version}-#{release}.src.rpm", build_time: time.ago, version_changed_at: 1.hour.ago }
      end
    end
    Package.create!(name: "code", builds:)

    get root_path
    expect(response.body.scan(/>code [^<]+</)).to eq([ ">code 1.10<" ])
    expect(response.body).to include("arch=x86_64&amp;distro=any&amp;pkg=code")

    get feed_path(pkg: "code")
    expect(response.body.scan("<entry>").size).to eq(1)
  end

  it "shows the changelog of the shown build in a closed section, with links for its references" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Package.create!(name: "vim", builds: [ { name: "vim", repo: "tw", distro: "tumbleweed", arch: "x86_64", source_rpm: "vim-9.2-1.src.rpm" } ])
    Changelog.create!(repo: "tw", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4, 12),
      "text" => "- Update to 9.2 <b>\n  * bsc#1200001, boo#7, cve-2026-1234\n  * gh#vim/vim#42\n  * see https://example.org/a?b=1&c=2." } ])

    get root_path(q: "vim")

    expect(response.body).to include("<summary>Package Changelog</summary>", %(<time datetime="2026-03-04">2026-03-04</time>), "- Update to 9.2 &lt;b&gt;",
      %(<a target="_blank" rel="nofollow noopener" href="https://bugzilla.suse.com/show_bug.cgi?id=1200001">bsc#1200001</a>),
      %(href="https://bugzilla.opensuse.org/show_bug.cgi?id=7">boo#7</a>),
      %(href="https://www.suse.com/security/cve/CVE-2026-1234/">cve-2026-1234</a>),
      %(href="https://github.com/vim/vim/issues/42">gh#vim/vim#42</a>),
      %(href="https://example.org/a?b=1&amp;c=2">https://example.org/a?b=1&amp;c=2</a>.))
  end

  it "shows no changelog section without data" do
    Package.create!(name: "vim", builds: [ { name: "vim", repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim")

    expect(response.body).not_to include("<details class=\"more\">")
  end

  it "says when nothing matches" do
    get root_path(q: "nothing-like-this")

    expect(response.body).to include("No packages match")
  end

  def linux_firefox(arch) = "Mozilla/5.0 (X11; Linux #{arch}; rv:140.0) Gecko/20100101 Firefox/140.0"
end

RSpec.describe "Page footer" do
  it "links the source code on every page" do
    # The statistics page reads the cron jobs from Redis.
    allow(Sidekiq::Cron::Job).to receive(:all).and_return([])
    [ root_path, distributions_path, stats_path ].each do |path|
      get path

      expect(response.body).to include(%(<footer>\n<a href="https://github.com/openSUSE/packages">Source code on GitHub</a>))
    end
  end
end

RSpec.describe "OpenSearch description" do
  it "links the search, and the home page links the description" do
    get opensearch_path

    expect(response.media_type).to eq("application/opensearchdescription+xml")
    expect(Nokogiri::XML(response.body).at_xpath("//os:Url", "os" => "http://a9.com/-/spec/opensearch/1.1/")["template"])
      .to eq("http://www.example.com/?q={searchTerms}")

    get root_path

    expect(response.body).to include(%(href="/opensearch.xml" rel="search"))
  end
end

RSpec.describe "Updates feed" do
  before do
    { "tw" => "tumbleweed", "leap" => "leap-16.0" }
      .each { |key, distro| Repository.create!(key:, distribution: distribution(distro), project: key, name: key, base_url: "https://example.org/#{key}") }
    Advisory.create!(repo: "leap", advisory_id: "leap-1", title: "Security update for vim", description: "Fixes CVE-2026-1.",
      issued_at: 2.days.ago, packages: [ { "name" => "vim", "arch" => "x86_64" } ])
    Advisory.create!(repo: "leap", advisory_id: "leap-2", title: "Recommended update for curl", issued_at: 3.days.ago, packages: [ { "name" => "curl" } ])
    { "vim" => 1, "curl" => 2 }.each do |name, hours|
      Package.create!(name:, builds: [ { name:, repo: "tw", distro: "tumbleweed", arch: "x86_64", version: "2.0", source_rpm: "#{name}-2.0-1.1.src.rpm",
        version_changed_at: hours.hours.ago } ])
    end
    Changelog.create!(repo: "tw", source_rpm: "vim-2.0-1.1.src.rpm", entries: [ { "author" => "a", "date" => 1.hour.ago, "text" => "- Update to 2.0" } ])
  end

  def entries = Nokogiri::XML(response.body).remove_namespaces!.xpath("//entry").map { it.at("title").text }

  it "lists the patch advisories and new versions of the landing page, newest first, with absolute links" do
    get feed_path

    expect(response.media_type).to eq("application/atom+xml")
    expect(entries).to eq([ "vim 2.0 · openSUSE Tumbleweed", "curl 2.0 · openSUSE Tumbleweed",
      "Patch advisory: Security update for vim · openSUSE Leap 16.0", "Patch advisory: Recommended update for curl · openSUSE Leap 16.0" ])
    expect(response.body).to include("- Update to 2.0", "CVE-2026-1", %(href="http://www.example.com/?arch=x86_64&amp;distro=leap-16.0&amp;pkg=vim&amp;q=vim"))
  end

  it "filters by distribution and package, and does not change the remembered selection" do
    get feed_path(distro: "leap-16.0")
    expect(entries).to eq([ "Patch advisory: Security update for vim · openSUSE Leap 16.0", "Patch advisory: Recommended update for curl · openSUSE Leap 16.0" ])
    expect(response.cookies).not_to have_key("updates")

    get feed_path(pkg: "VIM")
    expect(entries).to eq([ "vim 2.0 · openSUSE Tumbleweed", "Patch advisory: Security update for vim · openSUSE Leap 16.0" ])
    expect(response.body).to include("<title>openSUSE packages: updates of vim</title>")

    get feed_path(pkg: "missing")
    expect(response).to have_http_status(:not_found)
  end

  it "skips the new versions of Microsoft Edge, as the landing page does, but not in the feed of its package" do
    Repository.create!(key: "microsoft-edge", distribution: distribution("any"), project: "edge", name: "edge", base_url: "https://example.org/edge", tier: "third-party")
    Package.create!(name: "edge-canary", builds: [ { name: "edge-canary", repo: "microsoft-edge", distro: "any", arch: "x86_64", version: "9", version_changed_at: 1.minute.ago } ])

    get root_path
    expect(response.body).to include(">vim 2.0</a>")
    expect(response.body).not_to include("edge-canary")

    get feed_path
    expect(entries.join).not_to include("edge-canary")

    get feed_path(pkg: "edge-canary")
    expect(entries.join).to include("edge-canary 9")
  end

  it "is linked from the landing page with its selection, and from the package page with the package" do
    get root_path(updates: "leap-16.0")
    expect(response.body).to include(%(href="/updates.atom?distro=leap-16.0" rel="alternate"), %(aria-label="Atom feed of these updates" href="/updates.atom?distro=leap-16.0"))

    get package_path("vim")
    expect(response.body).to include(%(href="/updates.atom?pkg=vim" rel="alternate"))
  end
end
