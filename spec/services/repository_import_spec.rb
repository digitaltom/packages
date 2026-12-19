require "rails_helper"

RSpec.describe RepositoryImport do
  let(:repository) do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", priority: 10)
  end

  # Serves content as primary.xml, and files ({ type => content }) as the
  # other metadata files, each with a matching checksum.
  # Without signing_key, the repository has no repomd.xml.key.
  def stub_repodata(fixture, checksum: fixture, content: file_fixture("repodata/#{fixture}").read, files: {}, signing_key: nil,
    published_at: Time.utc(2026, 12, 1))
    served = { "primary.xml" => content }
    data = { "primary" => data_file("repodata/primary.xml", content) }
    files.each do |type, body|
      name = type == "appdata-icons" ? "appdata-icons.tar" : "#{type}.xml"
      served[name] = body
      data[type] = data_file("repodata/#{name}", body)
    end
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(checksum:, published_at:, files: data))
    allow(Repodata).to receive(:request) do |url, &block|
      raise Repodata::NotFound, "GET #{url} returned 404" if url.end_with?("repomd.xml.key") && !signing_key

      served["repomd.xml.key"] = signing_key
      block.call(http_response(served.fetch(File.basename(url))))
    end
  end

  def fixtures(*types) = types.to_h { [ it, file_fixture("repodata/#{it}.xml").read ] }

  it "imports every version of each package and architecture" do
    stub_repodata("primary.xml")

    expect(described_class.new(repository).call).to eq(:imported)

    vim = Package.find_by(name_key: "vim")
    expect(vim.builds.map { [ it.repo, it.distro, it.arch, it.version_release, it.tier ] })
      .to contain_exactly([ "tw-oss", "tumbleweed", "x86_64", "9.1.1-1.1", "official" ], [ "tw-oss", "tumbleweed", "x86_64", "9.1.2-1.1", "official" ])
    expect(vim.name_tokens).to include("vim")
    expect(vim.builds.map(&:location)).to contain_exactly("x86_64/vim-9.1.1-1.1.x86_64.rpm", "x86_64/vim-9.1.2-1.1.x86_64.rpm")
    expect(Package.pluck(:name)).to contain_exactly("vim", "vim-data", "python3.13-dollar")
    expect(repository.reload).to have_attributes(status: "ok", package_count: 3, published_at: Time.utc(2026, 12, 1),
      arches: %w[noarch x86_64], error: nil, locked_at: nil)
  end

  it "stores the source RPM, vendor, checksum, sizes and listed files of each build, and the group of the package" do
    stub_repodata("primary.xml")

    described_class.new(repository).call

    vim = Package.find_by(name_key: "vim")
    expect(vim.group).to eq("Productivity/Editors/Other")
    expect(vim.builds.max_by(&:build_time)).to have_attributes(checksum: "p2", checksum_type: "sha256", source_rpm: "vim-9.1.2-1.1.src.rpm",
      vendor: "openSUSE", package_size: 1000, installed_size: 3000, files: [ "/usr/bin/vim", "/etc/vimrc.local" ])
    expect(Package.find_by(name_key: "vim-data").builds.first).to have_attributes(source_rpm: "vim-9.1.2-1.1.src.rpm", files: [])
  end

  it "adds the AppStream data with its icon to the packages" do
    stub_repodata("primary.xml", files: fixtures("appdata").merge("appdata-icons" => icons_tar("64x64/org.vim.Vim.png" => "png")))

    described_class.new(repository).call

    vim = Package.find_by(name_key: "vim")
    expect(vim.app).to include("id" => "org.vim.Vim", "summary" => "The ubiquitous text editor", "icon" => "cG5n")
    expect(Package.find_by(name_key: "python3.13-dollar").app).to eq("id" => "org.example.Dollar", "name" => "Dollar")
    expect(Package.find_by(name_key: "vim-data")).to have_attributes(app: nil)
  end

  it "keeps the AppStream data of a package when a repository without it imports the package" do
    update = Repository.create!(key: "tw-update", distribution: distribution("tumbleweed"), project: "openSUSE:Factory:Update", name: "update",
      base_url: "https://example.org/tw-update", priority: 10)
    stub_repodata("primary.xml", files: fixtures("appdata"))
    described_class.new(repository).call
    stub_repodata("primary-v2.xml")

    described_class.new(update).call

    expect(Package.find_by(name_key: "vim")).to have_attributes(summary: "Vi IMproved, version 9.2", app: include("id" => "org.vim.Vim"))
  end

  it "stores one changelog per source RPM, and replaces those of dropped source RPMs" do
    stub_repodata("primary.xml", files: fixtures("other"))
    import = described_class.new(repository)
    import.call

    expect(Changelog.where(repo: "tw-oss").pluck(:source_rpm, :entries).to_h.transform_values { it.map { it["text"] } }).to eq(
      "vim-9.1.1-1.1.src.rpm" => [ "- Update to 9.1.1" ],
      "vim-9.1.2-1.1.src.rpm" => [ "- Fix the build", "- Update to 9.1.2:\n  * Fix a crash", "- Update to 9.1.1" ],
      "python-dollar-1.0-1.1.src.rpm" => []
    )
    expect(import.stats[:downloaded]).to eq(file_fixture("repodata/primary.xml").size + file_fixture("repodata/other.xml").size)

    stub_repodata("primary-v2.xml", files: fixtures("other"))
    described_class.new(repository).call

    expect(Changelog.where(repo: "tw-oss").pluck(:source_rpm)).to contain_exactly("python-dollar-1.0-1.1.src.rpm", "vim-9.2.0-1.1.src.rpm")
  end

  it "downloads other.xml only when the repository has new source RPMs" do
    stub_repodata("primary.xml", files: fixtures("other"))
    described_class.new(repository).call
    output = StringIO.new

    described_class.new(repository, force: true, logger: Logger.new(output)).call

    expect(output.string).not_to include("other.xml")
  end

  it "replaces the advisories of the repository" do
    stub_repodata("primary.xml", files: fixtures("updateinfo"))
    described_class.new(repository).call

    expect(Advisory.where(repo: "tw-oss").pluck(:advisory_id)).to contain_exactly("openSUSE-SU-2026:0001-1", "openSUSE-2026-2")
    expect(Advisory.find_by(advisory_id: "openSUSE-SU-2026:0001-1")).to have_attributes(type: "security", severity: "important",
      packages: [ { "name" => "vim", "version" => "9.1.2", "release" => "1.1", "arch" => "x86_64", "epoch" => 0 } ])

    content = file_fixture("repodata/updateinfo.xml").read.sub(%r{<update [^>]*type="recommended".*?</update>}m, "")
    stub_repodata("primary.xml", checksum: "new", files: { "updateinfo" => content })
    described_class.new(repository).call

    expect(Advisory.where(repo: "tw-oss").pluck(:advisory_id)).to eq([ "openSUSE-SU-2026:0001-1" ])
  end

  it "stores the signing key of the repository" do
    key = file_fixture("keys/opensuse.asc").read
    stub_repodata("primary.xml", signing_key: key)
    described_class.new(repository).call
    expect(repository.reload.signing_key).to eq(key)

    stub_repodata("primary.xml", checksum: "new")
    described_class.new(repository).call
    expect(repository.reload.signing_key).to be_nil
  end

  it "counts the downloaded bytes and the added and removed packages and builds" do
    stub_repodata("primary.xml")
    import = described_class.new(repository)
    import.call
    expect(import.stats).to eq(downloaded: file_fixture("repodata/primary.xml").size,
      packages_added: 3, packages_removed: 0, builds_added: 4, builds_removed: 0)

    content = file_fixture("repodata/primary.xml").read.gsub("<name>python3.13-dollar</name>", "<name>python3.13-euro</name>")
    stub_repodata("primary.xml", checksum: "new", content:)
    import = described_class.new(repository)
    import.call
    expect(import.stats).to include(packages_added: 1, packages_removed: 1, builds_added: 1, builds_removed: 1)
  end

  it "stores when the version of a package went up, and keeps that time for a rebuild" do
    changed_at = -> { Package.all.to_h { |package| [ package.name, package.builds.map(&:version_changed_at).uniq ] } }
    fixture = file_fixture("repodata/primary.xml").read
    stub_repodata("primary.xml")
    described_class.new(repository).call
    expect(changed_at.call).to eq("vim" => [ nil ], "vim-data" => [ nil ], "python3.13-dollar" => [ nil ])

    # vim and vim-data get a new version, python3.13-dollar only a new release.
    updated = fixture.gsub('ver="9.1.2"', 'ver="9.2.0"').sub('ver="1.0" rel="1.1"', 'ver="1.0" rel="2.1"')
    stub_repodata("primary.xml", checksum: "2", content: updated, published_at: Time.utc(2026, 12, 2))
    described_class.new(repository).call
    expect(changed_at.call).to eq("vim" => [ Time.utc(2026, 12, 2) ], "vim-data" => [ Time.utc(2026, 12, 2) ], "python3.13-dollar" => [ nil ])

    stub_repodata("primary.xml", checksum: "3", content: updated.gsub('ver="9.2.0" rel="1.1"', 'ver="9.2.0" rel="1.2"'), published_at: Time.utc(2026, 12, 3))
    described_class.new(repository).call
    expect(changed_at.call).to eq("vim" => [ Time.utc(2026, 12, 2) ], "vim-data" => [ Time.utc(2026, 12, 2) ], "python3.13-dollar" => [ nil ])
  end

  it "skips debug packages" do
    content = file_fixture("repodata/primary.xml").read
      .sub("<name>vim-data</name>", "<name>vim-debuginfo</name>").sub("<name>python3.13-dollar</name>", "<name>vim-debugsource</name>")
    stub_repodata("primary.xml", content:)

    described_class.new(repository).call

    expect(Package.pluck(:name)).to eq([ "vim" ])
  end

  it "merges names that differ only in case and keeps the exact name per build" do
    leap = Repository.create!(key: "leap", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", priority: 5)
    stub_repodata("primary.xml")
    described_class.new(repository).call
    stub_repodata("primary.xml", content: file_fixture("repodata/primary.xml").read.gsub("<name>vim</name>", "<name>VIM</name>"))
    described_class.new(leap).call

    vim = Package.find_by(name_key: "vim")
    expect(vim.name).to eq("vim")
    expect(vim.builds.map { [ it.repo, it.name ] }).to contain_exactly([ "tw-oss", "vim" ], [ "tw-oss", "vim" ], [ "leap", "VIM" ], [ "leap", "VIM" ])
  end

  it "writes only the packages whose data changed" do
    stub_repodata("primary.xml")
    described_class.new(repository).call
    written_at = Package.find_by(name_key: "vim").updated_at
    output = StringIO.new

    described_class.new(repository, force: true, logger: Logger.new(output)).call

    expect(output.string).to include("parsed 3 packages with 4 builds in", ", 0 new or changed")
    expect(Package.find_by(name_key: "vim").updated_at).to eq(written_at)
  end

  it "logs what it does" do
    stub_repodata("primary.xml")
    output = StringIO.new

    described_class.new(repository, logger: Logger.new(output)).call

    lines = output.string.lines.map { it.split(" : ", 2).last }
    expect(lines).to match([ /\Atw-oss: downloading \S*primary.xml \([\d.]+ \w+\) from https:\/\/example.org\/tw\n\z/,
      /\Atw-oss: parsed 3 packages with 4 builds in [\d.]+s, 3 new or changed\n\z/,
      /\Atw-oss: synced in [\d.]+s: wrote 3, removed 0 dropped packages, deleted 0 without builds, memory /
    ])
  end

  it "logs the progress of a long import" do
    stub_const("RepositoryImport::PROGRESS_INTERVAL", 0)
    stub_repodata("primary.xml")
    output = StringIO.new

    described_class.new(repository, logger: Logger.new(output)).call

    expect(output.string).to include("tw-oss: downloaded ", "parsed 4 packages, memory", "tw-oss: wrote 3 of 3 packages (100%)")
  end

  it "logs the memory as unknown where /proc is missing" do
    stub_repodata("primary.xml")
    allow(File).to receive(:read).and_call_original
    allow(File).to receive(:read).with("/proc/self/status").and_raise(Errno::ENOENT)
    output = StringIO.new

    described_class.new(repository, logger: Logger.new(output)).call

    expect(output.string).to include("synced in", "memory unknown")
  end

  it "stores values that start with $ as text" do
    stub_repodata("primary.xml")
    described_class.new(repository).call

    expect(Package.find_by(name_key: "python3.13-dollar").summary).to eq("$summary looks like a field path")
  end

  it "skips an unchanged repository" do
    stub_repodata("primary.xml")
    described_class.new(repository).call

    expect(described_class.new(repository).call).to eq(:unchanged)
    expect(described_class.new(repository, force: true).call).to eq(:imported)
  end

  it "replaces old builds, removes dropped packages and keeps the builds of other repositories" do
    leap = Repository.create!(key: "leap", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", priority: 5)
    stub_repodata("primary.xml")
    described_class.new(leap).call
    described_class.new(repository).call

    stub_repodata("primary-v2.xml")
    described_class.new(repository).call

    vim = Package.find_by(name_key: "vim")
    expect(vim.builds.map { [ it.repo, it.version_release ] }).to contain_exactly([ "leap", "9.1.1-1.1" ], [ "leap", "9.1.2-1.1" ], [ "tw-oss", "9.2.0-1.1" ])
    expect(vim.summary).to eq("Vi IMproved, version 9.2")
    expect(Package.find_by(name_key: "vim-data").builds.map(&:repo)).to eq([ "leap" ])
  end

  it "keeps the metadata of the repository with the higher priority" do
    leap = Repository.create!(key: "leap", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", priority: 5)
    stub_repodata("primary-v2.xml")
    described_class.new(repository).call
    stub_repodata("primary.xml")
    described_class.new(leap).call

    expect(Package.find_by(name_key: "vim").summary).to eq("Vi IMproved, version 9.2")
  end

  it "takes the metadata from a repository with a negative priority only for packages that no other repository has" do
    devel = Repository.create!(key: "devel", distribution: distribution("tumbleweed"), project: "devel:tools", name: "openSUSE_Tumbleweed",
      base_url: "https://example.org/devel", priority: -10, tier: "devel")
    stub_repodata("primary-v2.xml")
    described_class.new(repository).call
    stub_repodata("primary.xml")
    described_class.new(devel).call

    expect(Package.find_by(name_key: "vim").summary).to eq("Vi IMproved, version 9.2")
    expect(Package.find_by(name_key: "vim-data")).to have_attributes(summary: be_present, metadata_priority: -10)
    expect(Package.find_by(name_key: "vim-data").builds.map(&:tier)).to eq([ "devel" ])
  end

  it "takes the end of support of a distribution from the release build that rpm ranks highest, in all its repositories" do
    leap = distribution("leap-16.0")
    oss = Repository.create!(key: "leap-oss", distribution: leap, project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap")
    update = Repository.create!(key: "leap-update", distribution: leap, project: "openSUSE:Leap:16.0:Update", name: "update",
      base_url: "https://example.org/leap-update")

    stub_repodata("primary.xml", content: release_xml([ "16.0", "lp160.281.1", "2026-10-31" ], [ "16.0+leap", "lp160.264.1", "2027-11-30" ]))
    described_class.new(oss).call

    expect(oss.reload.release_builds).to eq([
      { "name" => "Leap-release", "epoch" => 0, "version" => "16.0+leap", "release" => "lp160.264.1", "end_of_life" => "2027-11-30" }
    ])
    expect(leap.reload.supported_until).to eq(Date.new(2027, 11, 30))

    stub_repodata("primary.xml", content: release_xml([ "16.0+leap", "lp160.264.2", "2028-04-30" ]))
    described_class.new(update).call

    expect(leap.reload.supported_until).to eq(Date.new(2028, 4, 30))

    leap.update!(end_of_life: "2026-01-31")
    expect(leap.supported_until).to eq(Date.new(2026, 1, 31))
    expect(leap).to be_end_of_life
  end

  it "leaves the catalog as it was when the download fails" do
    stub_repodata("primary.xml")
    described_class.new(repository).call
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(checksum: "new", published_at: Time.utc(2026, 12, 1),
      files: { "primary" => data_file("repodata/primary.xml", "x", checksum: "x") }))

    expect { described_class.new(repository).call }.to raise_error(Repodata::Error)
    expect(Package.count).to eq(3)
    expect(repository.reload).to have_attributes(status: "failed", locked_at: nil,
      error: "Repodata::Error: checksum mismatch for https://example.org/tw/repodata/primary.xml")
  end

  it "does nothing while another import holds the lock" do
    repository.set(locked_at: Time.current)

    expect(described_class.new(repository).call).to eq(:locked)
  end
end
