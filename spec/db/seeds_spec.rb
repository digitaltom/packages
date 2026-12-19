require "rails_helper"

RSpec.describe "db/seeds.rb" do
  # Every devel project builds for Tumbleweed, devel:languages:go only in its
  # Factory repository, and science also for Leap 16.0.
  before do
    allow(Repodata).to receive(:exist?) do |url|
      url.include?("/go/") ? url.include?("/openSUSE_Factory/") : url.match?(%r{/openSUSE_Tumbleweed/|/science/16\.0/})
    end
  end

  def seed = expect { Rails.application.load_seed }.to output(/tumbleweed\s+tumbleweed-oss/).to_stdout

  it "creates the distributions and repositories from config/repositories.yml" do
    seed

    tumbleweed = Repository.find_by(key: "tumbleweed-oss")
    expect(tumbleweed).to have_attributes(distro: "tumbleweed", priority: 10,
      base_url: "https://downloadcontent.opensuse.org/tumbleweed/repo/oss",
      public_url: "https://download.opensuse.org/tumbleweed/repo/oss")
    expect(tumbleweed.distribution).to have_attributes(name: "openSUSE Tumbleweed", url: "https://get.opensuse.org/tumbleweed/")
    expect(Distribution.find_by(key: "any").url).to be_nil
    expect(tumbleweed.distribution.repositories).to include(tumbleweed)
    expect(Distribution.ordered.pluck(:key)).to eq(%w[tumbleweed slowroll leap-16.1 leap-16.0 leap-15.6 sle-16.1 sle-16.0 sle-15-sp7 any])
    expect(Repository.find_by(key: "tumbleweed-devel-languages-python")).to have_attributes(distro: "tumbleweed", tier: "devel", priority: -10,
      base_url: "https://downloadcontent.opensuse.org/repositories/devel:/languages:/python/openSUSE_Tumbleweed",
      public_url: "https://download.opensuse.org/repositories/devel:/languages:/python/openSUSE_Tumbleweed")
    expect(Repository.find_by(key: "tumbleweed-devel-languages-go")).to have_attributes(name: "openSUSE_Factory")
    expect(Repository.find_by(key: "tumbleweed-devel-libraries-c-cpp")).to have_attributes(project: "devel:libraries:c_c++")
    expect(Repository.where(project: "science").pluck(:key)).to contain_exactly("tumbleweed-science", "leap-16.0-science")
    expect(Repository.find_by(key: "sle-16.0-bci-x86_64")).to have_attributes(tier: "official",
      base_url: "https://updates.suse.com/SUSE/Products/SLE-BCI/16.0/x86_64/product",
      public_url: "https://updates.suse.com/SUSE/Products/SLE-BCI/16.0/x86_64/product")
    expect(Repository.find_by(key: "tumbleweed-shells-fish")).to have_attributes(name: "openSUSE_Tumbleweed")
    packman = "https://ftp.gwdg.de/pub/linux/misc/packman/suse/openSUSE_Leap_16.0"
    expect(Repository.find_by(key: "leap-16.0-packman")).to have_attributes(tier: "third-party", base_url: packman, public_url: packman)
    expect(Repository.find_by(key: "vscode")).to have_attributes(distro: "any", base_url: "https://packages.microsoft.com/yumrepos/vscode")
  end

  it "removes a distribution and a repository that the configuration no longer lists, with its builds" do
    Repository.create!(key: "old", distribution: distribution("leap-15.5"), project: "openSUSE:Leap:15.5", name: "oss", base_url: "x")
    # The seed creates this repository again under a new key.
    Repository.create!(key: "devel-languages-perl", distribution: distribution("tumbleweed"), project: "devel:languages:perl", name: "openSUSE_Tumbleweed", base_url: "x")
    Package.create!(name: "only-old", builds: [ { repo: "old", distro: "leap-15.5", arch: "noarch" } ])
    Package.create!(name: "both", builds: [ { repo: "old", arch: "noarch" }, { repo: "tumbleweed-oss", arch: "noarch" } ])

    seed

    expect(Repository.where(:key.in => %w[old devel-languages-perl])).to be_empty
    expect(Repository.find_by(key: "tumbleweed-devel-languages-perl")).to be_present
    expect(Distribution.where(key: "leap-15.5")).to be_empty
    expect(Package.pluck(:name)).to eq([ "both" ])
    expect(Package.find_by(name_key: "both").builds.map(&:repo)).to eq([ "tumbleweed-oss" ])
  end

  it "changes nothing when the server fails" do
    Repository.create!(key: "old", distribution: distribution("leap-15.5"), project: "openSUSE:Leap:15.5", name: "oss", base_url: "x")
    allow(Repodata).to receive(:exist?).and_raise(Repodata::Error, "HEAD returned 503")

    expect { Rails.application.load_seed }.to raise_error(Repodata::Error)
    expect(Repository.pluck(:key)).to eq([ "old" ])
  end
end
