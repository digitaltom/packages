require "rails_helper"

RSpec.describe "Show pages" do
  let!(:repository) do
    Repository.create!(key: "leap-16.0-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0",
      name: "oss", base_url: "https://example.org/leap", status: "failed", error: "Repodata::Error: GET returned 404",
      arches: %w[noarch x86_64])
  end

  before do
    Package.create!(name: "python3.13-requests", summary: "HTTP library", description: "Requests for humans.",
      license: "Apache-2.0", url: "https://requests.readthedocs.io", builds: [
        { repo: "leap-16.0-oss", distro: "leap-16.0", arch: "noarch", version: "2.32.3", release: "1.2",
          location: "noarch/python3.13-requests-2.32.3-1.2.noarch.rpm" }
      ])
  end

  it "shows a distribution with its package count and a lazy repository table" do
    get distribution_path("leap-16.0")

    expect(response.body).to include("openSUSE Leap 16.0", "<dd>1</dd>", %(src="/repositories?distro=leap-16.0"))
    expect(response.body).not_to include("Website")

    distribution("leap-16.0").update!(url: "https://get.opensuse.org/leap/16.0/")
    get distribution_path("leap-16.0")
    expect(response.body).to include(%(<a href="https://get.opensuse.org/leap/16.0/">https://get.opensuse.org/leap/16.0/</a>))
  end

  it "shows the end of support of a distribution" do
    distribution("leap-16.0").set(detected_end_of_life: Date.current + 1.year)
    get distribution_path("leap-16.0")
    expect(response.body).to include("supported until #{(Date.current + 1.year).iso8601}")

    distribution("leap-16.0").set(detected_end_of_life: Date.current - 1.day)
    get repository_path(repository)
    expect(response.body).to include("end of life #{(Date.current - 1.day).iso8601}")
  end

  it "shows a rolling release instead of the end of support, even with a detected date" do
    distribution("tumbleweed").set(rolling: true, detected_end_of_life: Date.current + 1.year)
    get distribution_path("tumbleweed")
    expect(response.body).to include("<dt>Support</dt>", "rolling release")
    expect(response.body).not_to include("supported until")

    Package.find_by(name_key: "python3.13-requests").builds.create!(repo: "tw-oss", distro: "tumbleweed", arch: "x86_64")
    get package_path("python3.13-requests", distro: "tumbleweed")
    expect(response.body).to include(%(<span class="muted">rolling release</span>))
  end

  it "shows only the repositories of a distribution in the table, linked to their pages" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw")

    get repositories_path(distro: "leap-16.0")

    expect(response.body).to include(%(href="/repositories/leap-16.0-oss"))
    expect(response.body).not_to include("tw-oss")
  end

  it "links a repository to its public URL, or to its base URL without one" do
    get repository_path(repository)
    expect(response.body).to include(%(href="https://example.org/leap"))

    repository.update!(public_url: "https://mirror.example.org/leap")
    get repository_path(repository)
    expect(response.body).to include(%(href="https://mirror.example.org/leap"))
  end

  it "links each package to its page with the distribution and an architecture of the repository" do
    repository.update!(arches: %w[aarch64 noarch x86_64])
    cookies[:arch] = "aarch64"
    get repository_path(repository)
    expect(response.body).to include(%(href="/python3.13-requests?arch=aarch64&amp;distro=leap-16.0"))

    repository.update!(arches: %w[noarch s390x])
    get repository_path(repository)
    expect(response.body).to include(%(href="/python3.13-requests?arch=s390x&amp;distro=leap-16.0"))

    repository.update!(arches: %w[noarch])
    get repository_path(repository)
    expect(response.body).to include(%(href="/python3.13-requests?distro=leap-16.0"))
  end

  it "filters the packages of a repository by a part of the name" do
    Package.create!(name: "python3.13-urllib3", builds: [ { repo: "leap-16.0-oss", distro: "leap-16.0", arch: "noarch" } ])

    get repository_path(repository, q: "Requests")

    expect(response.body).to include(%(<span class="count" id="package-count">1<span class="unit"> package</span></span>), %(href="/python3.13-requests?arch=x86_64&amp;distro=leap-16.0"))
    expect(response.body).not_to include("urllib3")

    get repository_path(repository, q: "(")

    expect(response.body).to include(%(0<span class="unit"> packages</span>))
  end

  it "shows how to add a repository with zypper" do
    get repository_path(repository)

    expect(response.body).to include("sudo zypper addrepo --refresh https://example.org/leap leap-16.0-oss\nsudo zypper refresh")
  end

  it "shows the signing key of a repository" do
    get repository_path(repository)
    expect(response.body).to include("<dt>Signing key</dt>", "None")

    repository.update!(signing_key: file_fixture("keys/opensuse.asc").read)
    get repository_path(repository)
    expect(response.body).to include("openSUSE Project Signing Key", "AD48 5664 E901 B867 051A B15F 35A2 F86E 29B7 00A4",
      "created 2022-06-20,", "expires", "2030-05-27", "https://example.org/leap/repodata/repomd.xml.key", "BEGIN PGP PUBLIC KEY BLOCK")

    repository.update!(signing_key: "garbage")
    get repository_path(repository)
    expect(response.body).to include("The key cannot be read.")
  end

  it "shows a repository with its status, error, and packages" do
    get repository_path(repository)

    expect(response.body).to include("openSUSE:Leap:16.0", "failed", "Repodata::Error: GET returned 404", "noarch, x86_64",
      %(href="/distributions/leap-16.0"), %(href="/python3.13-requests?arch=x86_64&amp;distro=leap-16.0"), %(1<span class="unit"> package</span>))
  end

  it "shows a package with its metadata and builds" do
    get package_path("Python3.13-Requests")

    expect(response.body).to include("Requests for humans.", "Apache-2.0", %(href="https://requests.readthedocs.io"),
      %(href="/repositories/leap-16.0-oss"), %(class="external" title="https://example.org/leap"), "2.32.3-1.2",
      %(href="https://example.org/leap/noarch/python3.13-requests-2.32.3-1.2.noarch.rpm"))
    expect(response.body).not_to include("/api/v1/packages")
  end

  it "redirects the old package address to the short one and keeps the query" do
    get "/packages/python3.13-requests?distro=leap-16.0"
    expect(response).to redirect_to("/python3.13-requests?distro=leap-16.0")

    get "/packages/python3.13-requests"
    expect(response).to redirect_to("/python3.13-requests")
  end

  it "lists the programs and the configuration files of all builds" do
    get package_path("python3.13-requests")
    expect(response.body).not_to include("<dt>Programs</dt>", "<dt>Config</dt>")

    package = Package.find_by(name_key: "python3.13-requests")
    package.builds.create!(repo: "tw-oss", distro: "tumbleweed", arch: "x86_64", files: %w[/usr/bin/requests /etc/requests.conf /usr/bin/a])
    package.builds.create!(repo: "tw-oss", distro: "tumbleweed", arch: "aarch64", files: %w[/usr/bin/requests])

    get package_path("python3.13-requests", distro: "leap-16.0")
    expect(response.body).to include(%(<dt>Programs</dt>\n<dd>\n<ul class="files">\n<li>/usr/bin/a</li>\n<li>/usr/bin/requests</li>\n</ul>\n</dd>\n) +
      %(<dt>Config</dt>\n<dd>\n<ul class="files">\n<li>/etc/requests.conf</li>))
  end

  it "shows the group, and the installed size after the download size" do
    package = Package.find_by(name_key: "python3.13-requests")
    package.builds.first.update!(package_size: 1024)
    get package_path("python3.13-requests")
    expect(response.body).to include(%(<span class="size">1 KB</span>))
    expect(response.body).not_to include("<dt>Group</dt>")

    package.update!(group: "Development/Languages/Python")
    package.builds.first.update!(installed_size: 2048)
    get package_path("python3.13-requests")
    expect(response.body).to match(%r{<dt>Group</dt>\s*<dd>Development/Languages/Python</dd>})
    expect(response.body).to include(%(<span class="size">1 KB<span class="installed"> · 2 KB installed</span></span>))
  end

  it "lists the 5 newest advisories of a package, linked to their pages" do
    get package_path("python3.13-requests")
    expect(response.body).not_to include("Latest patch advisories")

    advisories = (1..6).map do |days|
      Advisory.create!(repo: "leap-16.0-oss", advisory_id: "leap-#{days}", title: "Update #{days}", severity: "important", issued_at: days.days.ago,
        references: [ { "type" => "cve", "id" => "CVE-2026-#{days}" } ], packages: [ { "name" => "python3.13-requests" } ])
    end
    Advisory.create!(repo: "leap-16.0-oss", advisory_id: "other", title: "Update for curl", issued_at: 1.hour.ago, packages: [ { "name" => "curl" } ])

    get package_path("python3.13-requests")
    expect(response.body.scan(/>Update [^<]+</)).to eq((1..5).map { ">Update #{it}<" })
    expect(response.body).to include("Latest patch advisories", %(href="/advisories/#{advisories.first.id}"), "(Fixes 1 CVE)", "badge important", "openSUSE Leap 16.0 ·")
  end

  it "filters the builds of a package by distribution and architecture" do
    package = Package.find_by(name_key: "python3.13-requests")
    package.builds.create!(repo: "tw-oss", distro: "tumbleweed", arch: "x86_64", version: "2.32.4", release: "1.1")
    package.builds.create!(repo: "tw-oss", distro: "tumbleweed", arch: "aarch64", version: "2.32.4", release: "1.2")

    get package_path("python3.13-requests", distro: "tumbleweed", arch: "x86_64")

    expect(response.body).to include("2.32.4-1.1", %(<option selected="selected" value="tumbleweed">))
    expect(response.body).not_to include("2.32.4-1.2", "2.32.3-1.2")

    get package_path("python3.13-requests", arch: "x86_64")

    expect(response.body).to include("2.32.4-1.1", "2.32.3-1.2")
    expect(response.body).not_to include("2.32.4-1.2")
  end

  it "shows all architectures when the package has no build of the selected architecture" do
    get package_path("python3.13-requests", arch: "x86_64")

    expect(response.body).to include(%(<option value="">All architectures</option>), "2.32.3-1.2")
    expect(response.body).not_to include(%(value="x86_64"))
  end

  it "shows the newest version of each repository as the search does: date, script, repository, download and changelog" do
    package = Package.find_by(name_key: "python3.13-requests")
    package.builds.first.update!(build_time: 2.months.ago, source_rpm: "python-requests-2.32.3-1.2.src.rpm", package_size: 2048)
    changelog = Changelog.create!(repo: "leap-16.0-oss", source_rpm: "python-requests-2.32.3-1.2.src.rpm",
      entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Update to 2.32.3" } ])

    get package_path("python3.13-requests")

    expect(response.body).to include("<strong>2.32.3-1.2</strong>", "· <time", "2 months ago",
      "sudo zypper install python3.13-requests", "<dt>Repository</dt>", "<dt>Download</dt>",
      "python3.13-requests-2.32.3-1.2.noarch.rpm", "2 KB", %(<span class="badge noarch">noarch</span>), "Package Changelog", %(src="/changelogs/#{changelog.id}"))
    expect(response.body).not_to include("- Update to 2.32.3", "not officially supported")

    expect(response.body).not_to include("<dt>Source</dt>")

    repository.update!(project: "devel:languages:python", tier: "devel")
    package.builds.first.update!(tier: "devel")
    get package_path("python3.13-requests")
    expect(response.body).to include(%(<p class="note">This repository is not officially supported by openSUSE.</p>\n<div class="commands"),
      "<dt>Source</dt>", %(href="https://build.opensuse.org/package/show/devel:languages:python/python-requests">python-requests</a>))
  end

  it "lists every version of a build, newest first" do
    package = Package.find_by(name_key: "python3.13-requests")
    package.builds.first.update!(build_time: Time.utc(2026, 1, 1))
    package.builds.create!(repo: "leap-16.0-oss", distro: "leap-16.0", arch: "noarch", version: "2.32.4", release: "1.1",
      build_time: Time.utc(2026, 6, 1))

    get package_path("python3.13-requests")

    expect(response.body.index("2.32.4-1.1")).to be < response.body.index("1 older version")
    expect(response.body.index("1 older version")).to be < response.body.index("2.32.3-1.2")
  end

  it "does not link a homepage that is not http or https" do
    Package.find_by(name_key: "python3.13-requests").set(url: "javascript:alert(1)")

    get package_path("python3.13-requests")

    expect(response.body).not_to include("javascript:alert")
  end

  it "answers 404 for unknown keys and names" do
    [ distribution_path("nope"), repository_path("nope"), package_path("nope") ].each do |path|
      get path
      expect(response).to have_http_status(:not_found)
    end
  end
end
