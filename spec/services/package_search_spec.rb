require "rails_helper"

RSpec.describe PackageSearch do
  def package(name, summary: "A package", distro: "tumbleweed", arch: "x86_64")
    Package.create!(name:, summary:, builds: [ { repo: "tw-oss", distro:, arch:, version: "1", release: "1" } ])
  end

  def names(query, **options)
    described_class.new(query, **options).call.packages.map(&:name)
  end

  before do
    package "vim-data", arch: "noarch"
    package "gvim"
    package "vim"
    package "neovim", summary: "Vim-fork focused on extensibility"
    package "libreoffice", distro: "leap-16.0"
    package "nano", summary: "Small text editor"
  end

  it "ranks the exact name, then prefixes, then matches inside names, then text matches" do
    expect(names("vim")).to eq(%w[vim vim-data gvim neovim])
  end

  it "finds a part of a name" do
    expect(names("office")).to eq(%w[libreoffice])
  end

  it "finds words in the summary" do
    expect(names("editor")).to eq(%w[nano])
  end

  it "filters by distribution and architecture, and counts noarch for every architecture" do
    expect(names("vim", arch: "aarch64")).to eq(%w[vim-data])
    expect(names("office", distro: "tumbleweed")).to eq([])
  end

  it "pages the results" do
    result = described_class.new("vim", page: 2, per_page: 3).call

    expect(result.packages.map(&:name)).to eq(%w[neovim])
    expect(result.total).to eq(4)
  end

  it "returns all packages in the order of their names for an empty query, with the filters and pages" do
    expect(names("  ")).to eq(%w[gvim libreoffice nano neovim vim vim-data])
    expect(names("", distro: "tumbleweed", arch: "aarch64")).to eq(%w[vim-data])

    result = described_class.new("", page: 2, per_page: 4).call
    expect(result.packages.map(&:name)).to eq(%w[vim vim-data])
    expect(result.total).to eq(6)
  end
end

RSpec.describe PackageSearch, ".rank" do
  it "puts the exact match first and shorter names before longer names" do
    expect(described_class.rank("vim", %w[vim-data vim vim-x], %w[gvim vim], %w[neovim gvim]))
      .to eq(%w[vim vim-x vim-data gvim neovim])
  end
end
