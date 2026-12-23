require "rails_helper"

RSpec.describe PackageSearch do
  def package(name, summary: "A package", distro: "tumbleweed", arch: "x86_64", files: [])
    Package.create!(name:, summary:, builds: [ { repo: "tw-oss", distro:, arch:, version: "1", release: "1", files: } ])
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

  it "finds the packages with a command of that name, or with a file below a path" do
    package "ripgrep", files: %w[/usr/bin/rg]
    package "openssh-server", distro: "leap-16.0", files: %w[/etc/ssh/sshd_config /usr/sbin/sshd]
    package "rgb", files: %w[/usr/bin/showrgb]

    expect(names("rg")).to eq(%w[ripgrep rgb])
    expect(names("RG")).to eq(%w[ripgrep rgb])
    expect(names("sshd")).to eq(%w[openssh-server])
    expect(names("/etc/ssh/")).to eq(%w[openssh-server])
    expect(names("/usr/bin/r")).to eq(%w[ripgrep])
    # A path that leads only into a top directory skips the file search.
    expect(names("/etc/")).to eq([])
    expect(names("/usr/b")).to eq([])
    expect(names("sshd", distro: "tumbleweed")).to eq([])
  end

  it "ranks a command after the exact name and before the other names, and an exact path before longer paths" do
    package "busybox-vi", files: %w[/usr/bin/vim]
    package "a-tools", files: %w[/usr/bin/vimdiff]

    expect(names("vim")).to eq(%w[vim busybox-vi vim-data gvim neovim])
    expect(names("/usr/bin/vim")).to start_with("busybox-vi", "a-tools")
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
  it "puts the exact name first, then the file matches, and shorter names before longer names" do
    expect(described_class.rank("vim", %w[busybox-vi vim], %w[vim-data vim vim-x], %w[gvim vim], %w[neovim gvim]))
      .to eq(%w[vim busybox-vi vim-x vim-data gvim neovim])
  end
end
