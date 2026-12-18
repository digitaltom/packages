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
    Distribution.create!(key: "any", name: "any openSUSE", position: 2)
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", arches: %w[aarch64 x86_64])
    Package.create!(name: "vim", builds: [ { repo: "tw-oss", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim", distro: "", arch: "")

    expect(response.body).to match(%r{Search across\s*<a href="/distributions">2 distributions</a>\s*and 1 repository})
    expect(response.body).to match(%r{<h3>Install on</h3>\s*<select})
    expect(response.body.scan(/<option[^>]*value="([^"]+)">\1</).flatten).to eq(%w[aarch64 ppc64le s390x x86_64])
    expect(response.body).not_to include("All distributions", "All architectures")
    expect(response.body).to include('<option selected="selected" value="tumbleweed">', '<option selected="selected" value="x86_64">')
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

    expect(response.body).to include(%(href="/packages/vim?arch=x86_64&amp;distro=tumbleweed"))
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
      %(<p class="note">This package is not officially supported by openSUSE.</p>))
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

  it "searches all distributions, and offers only the distributions and architectures with builds" do
    distribution("tumbleweed")
    distribution("leap-16.0")
    Package.create!(name: "vim", builds: [ { repo: "leap", distro: "leap-16.0", arch: "x86_64" },
      { repo: "tw", distro: "tumbleweed", arch: "aarch64" } ])

    get root_path(q: "vim", distro: "leap-16.0", arch: "aarch64")
    expect(response.body).to match(%r{<span class="count" id="result-count">1 package</span>})
      .and include('<option selected="selected" value="leap-16.0">', '<option selected="selected" value="x86_64">',
        '<option disabled="disabled" value="aarch64">')
    expect(cookies[:arch]).to eq("aarch64")

    get root_path(q: "vim", page: "1", pkg: "vim", distro: "tumbleweed"), headers: { "Turbo-Frame" => "package" }
    expect(response.body).to start_with(%(<turbo-frame id="package">))
      .and include('<option selected="selected" value="aarch64">', '<option disabled="disabled" value="x86_64">')
  end

  it "says when a package has no build for a listed distribution and architecture" do
    distribution("tumbleweed")
    Package.create!(name: "vim", builds: [ { repo: "tw", distro: "tumbleweed", arch: "i586" } ])

    get root_path(q: "vim")

    expect(response.body).to include("No build for a listed distribution and architecture.")
    expect(response.body).not_to include("sudo zypper install", "Install on")
  end

  it "updates the count in the search field with a stream in the results frame" do
    Package.create!(name: "vim", builds: [ { repo: "tw", distro: "tumbleweed", arch: "x86_64" } ])

    get root_path(q: "vim"), headers: { "Turbo-Frame" => "results" }

    expect(response.body).to include(%(<turbo-stream action="update" target="result-count"><template>1 package</template></turbo-stream>))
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
    expect(response.body).to include(">sudo zypper install vim<", %(<span class="badge official">official</span>))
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
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [ { repo: "tw", distro: "tumbleweed", arch: "aarch64",
      version: "9.2", release: "1", source_rpm: "vim-9.2-1.src.rpm" } ])
    Changelog.create!(repo: "tw", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Fix bsc#1" } ])
    Repository.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss", base_url: "https://example.org/tw")
    Advisory.create!(repo: "tw", advisory_id: "openSUSE-SU-2026:0001-1", severity: "critical", title: "Security update for vim",
      issued_at: 2.days.ago, packages: [ { "name" => "vim", "arch" => "aarch64", "version" => "9.2", "release" => "1" }, { "name" => "vim-data" } ])
    Advisory.create!(repo: "tw", advisory_id: "openSUSE-RU-2026:0002-1", title: "Recommended update for curl", issued_at: 1.day.ago)
    Advisory.create!(repo: "tw", advisory_id: "no-date", title: "Undated update")
    Advisory.create!(repo: "gone", advisory_id: "openSUSE-RU-2026:0003-1", title: "Recommended update for nano-doc",
      issued_at: 3.days.ago, packages: [ { "name" => "nano-doc", "arch" => "noarch" } ])

    [ root_path, root_path(q: " ") ].each do |path|
      get path

      expect(response.body).to include("Latest updates", %(<a data-turbo-frame="_top" href="/?arch=aarch64&amp;distro=tumbleweed&amp;pkg=vim&amp;q=vim">Security update for vim</a>),
        %(<span class="badge critical">critical</span>), "openSUSE Tumbleweed ·",
        %(href="/?pkg=nano-doc&amp;q=nano-doc">Recommended update for nano-doc</a>), "<summary>Changelog</summary>", ">bsc#1</a>")
      expect(response.body.scan("<summary>Changelog</summary>").size).to eq(1)
      expect(response.body.index("Recommended update for curl")).to be < response.body.index("Security update for vim")
      expect(response.body).not_to include("Vi IMproved", "Undated update", %(href="/?pkg=&amp;q="))
    end
  end

  it "shows the changelog of the shown build in a closed section, with links for its references" do
    Distribution.create!(key: "tumbleweed", name: "openSUSE Tumbleweed", position: 0)
    Package.create!(name: "vim", builds: [ { name: "vim", repo: "tw", distro: "tumbleweed", arch: "x86_64", source_rpm: "vim-9.2-1.src.rpm" } ])
    Changelog.create!(repo: "tw", source_rpm: "vim-9.2-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4, 12),
      "text" => "- Update to 9.2 <b>\n  * bsc#1200001, boo#7, cve-2026-1234\n  * gh#vim/vim#42\n  * see https://example.org/a?b=1&c=2." } ])

    get root_path(q: "vim")

    expect(response.body).to include("<summary>Package Changelog</summary>", %(<time datetime="2026-03-04">2026-03-04</time>), "- Update to 9.2 &lt;b&gt;",
      %(<a target="_blank" rel="nofollow noopener" href="https://bugzilla.suse.com/show_bug.cgi?id=1200001">bsc#1200001</a>),
      %(href="https://bugzilla.suse.com/show_bug.cgi?id=7">boo#7</a>),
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
