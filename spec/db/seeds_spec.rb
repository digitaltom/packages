require "rails_helper"

RSpec.describe "db/seeds.rb" do
  def seed = expect { Rails.application.load_seed }.to output(/tumbleweed\s+tumbleweed-oss/).to_stdout

  it "creates the distributions and repositories from config/repositories.yml" do
    seed

    tumbleweed = Repository.find_by(key: "tumbleweed-oss")
    expect(tumbleweed).to have_attributes(distro: "tumbleweed", priority: 10,
      base_url: "https://downloadcontent.opensuse.org/tumbleweed/repo/oss",
      public_url: "https://download.opensuse.org/tumbleweed/repo/oss")
    expect(tumbleweed.distribution.name).to eq("openSUSE Tumbleweed")
    expect(tumbleweed.distribution.repositories).to include(tumbleweed)
    expect(Distribution.ordered.pluck(:key)).to eq(%w[tumbleweed leap-16.0 leap-15.6 sle-16.1 sle-16.0 sle-15-sp7])
    expect(Repository.find_by(key: "devel-languages-python")).to have_attributes(distro: "tumbleweed", tier: "devel", priority: -10,
      base_url: "https://downloadcontent.opensuse.org/repositories/devel:/languages:/python/openSUSE_Tumbleweed",
      public_url: "https://download.opensuse.org/repositories/devel:/languages:/python/openSUSE_Tumbleweed")
    expect(Repository.find_by(key: "sle-16.0-bci-x86_64")).to have_attributes(tier: "official",
      base_url: "https://updates.suse.com/SUSE/Products/SLE-BCI/16.0/x86_64/product",
      public_url: "https://updates.suse.com/SUSE/Products/SLE-BCI/16.0/x86_64/product")
  end

  it "removes a distribution and a repository that the configuration no longer lists, with its builds" do
    Repository.create!(key: "old", distribution: distribution("leap-15.5"), project: "openSUSE:Leap:15.5", name: "oss", base_url: "x")
    Package.create!(name: "only-old", builds: [ { repo: "old", distro: "leap-15.5", arch: "noarch" } ])
    Package.create!(name: "both", builds: [ { repo: "old", arch: "noarch" }, { repo: "tumbleweed-oss", arch: "noarch" } ])

    seed

    expect(Repository.where(key: "old")).to be_empty
    expect(Distribution.where(key: "leap-15.5")).to be_empty
    expect(Package.pluck(:name)).to eq([ "both" ])
    expect(Package.find_by(name_key: "both").builds.map(&:repo)).to eq([ "tumbleweed-oss" ])
  end
end
