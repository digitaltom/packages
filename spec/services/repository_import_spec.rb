require "rails_helper"

RSpec.describe RepositoryImport do
  let(:repository) do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", priority: 10)
  end

  # Serves content as primary.xml, with a matching checksum.
  def stub_repodata(fixture, checksum: fixture, content: file_fixture("repodata/#{fixture}").read)
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(
      checksum:, primary_href: "repodata/primary.xml", primary_checksum_type: "sha256",
      primary_checksum: Digest::SHA256.hexdigest(content), primary_size: content.bytesize, published_at: Time.utc(2026, 12, 1)
    ))
    response = instance_double(Net::HTTPOK)
    allow(response).to receive(:read_body).and_yield(content)
    allow(Repodata).to receive(:request).and_yield(response)
  end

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

    expect(output.string).to include("0 of 3 packages are new or changed")
    expect(Package.find_by(name_key: "vim").updated_at).to eq(written_at)
  end

  it "logs what it does" do
    stub_repodata("primary.xml")
    output = StringIO.new

    described_class.new(repository, logger: Logger.new(output)).call

    expect(output.string).to include("tw-oss: downloading and parsing", "and parsed 4 packages",
      "tw-oss: wrote 3 packages", "tw-oss: synced in")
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
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(
      checksum: "new", primary_href: "repodata/primary.xml", primary_checksum_type: "sha256", primary_checksum: "x", primary_size: 1, published_at: Time.utc(2026, 12, 1)
    ))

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
