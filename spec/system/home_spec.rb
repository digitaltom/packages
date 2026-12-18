require "rails_helper"

RSpec.describe "Home page" do
  before do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", status: "ok", repomd_checksum: "old", package_count: 52_890,
      arches: %w[noarch x86_64], imported_at: 1.hour.ago, published_at: 2.hours.ago)
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(checksum: "new", published_at: 1.hour.ago, files: {}))
    Package.create!(name: "vim", summary: "Vi IMproved text editor", builds: [
      { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64", version: "9.1", release: "1.1", build_time: 1.day.ago, tier: "official" },
      { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "aarch64", version: "9.0", release: "1.1", build_time: 2.days.ago, tier: "official" }
    ])
    Package.create!(name: "nano", summary: "Small text editor", builds: [ { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64" } ])
  end

  it "shows the repository status and searches while the user types" do
    visit distributions_path

    within("turbo-frame#repositories") do
      expect(page).to have_css(".repo-list li", text: /tumbleweed-oss\s+official\s+needs sync\s+52,890 packages · published about 1 hour ago · synced about 1 hour ago/)
    end

    visit root_path
    fill_in "q", with: "vim"

    within("turbo-frame#results") do
      expect(page).to have_css(".detail h2", text: "vim")
      expect(page).to have_css(".detail .facts", text: /Version\s+9.1-1.1 · 1 day ago\s+Repository\s+tumbleweed-oss official/)
      expect(page).to have_no_text("nano")
    end
    expect(page).to have_current_path(/[?&]q=vim/)
    expect(page).to have_css(".search-field .count", text: "1 package")
    expect(page).to have_select("arch", selected: "x86_64", disabled_options: %w[ppc64le s390x])
    select "aarch64", from: "arch"
    expect(page).to have_css(".detail .facts", text: /Version\s+9.0-1.1/)
    select "x86_64", from: "arch"
    expect(page).to have_css(".detail .facts", text: /Version\s+9.1-1.1/)

    within(".detail") { click_on "vim" }
    expect(page).to have_css("h1", text: "vim")
    expect(page).to have_css(".repo-group", text: /openSUSE Tumbleweed\s+9.1-1.1\s+tumbleweed-oss\s+official\s+released 1 day ago · x86_64/)

    click_on "tumbleweed-oss"
    expect(page).to have_css("h1", text: "tumbleweed-oss")

    visit root_path(q: "editor")
    expect(page).to have_css(".results", text: /nano.*vim|vim.*nano/m)
    within(".results") { click_on "vim" }
    expect(page).to have_css(".detail h2", text: "vim")
    expect(page).to have_css(".results a[aria-current]", count: 1, text: "vim")
    expect(page).to have_current_path(/[?&]pkg=vim/)

    visit root_path(q: "vim")
    click_on "Clear search"
    expect(page).to have_field("q", with: "")
    expect(page).to have_css(".landing", text: "Search the packages of the openSUSE distributions")
    expect(page).to have_no_css(".results")
    expect(page).to have_css(".search-field .count", text: "", exact_text: true)
  end

  it "opens an update of the landing page as a search with its own address" do
    Advisory.create!(repo: "tumbleweed-oss", advisory_id: "openSUSE-SU-2026:0001-1", severity: "important",
      title: "Security update for vim", issued_at: 1.day.ago, packages: [ { "name" => "vim", "arch" => "aarch64" } ])
    visit root_path

    click_on "Security update for vim"

    expect(page).to have_css(".detail h2", text: "vim")
    expect(page).to have_current_path(root_path(arch: "aarch64", distro: "tumbleweed", pkg: "vim", q: "vim"))
    expect(page).to have_field("q", with: "vim")
    expect(page).to have_select("arch", selected: "aarch64")
    expect(page).to have_css(".detail .facts", text: /Version\s+9.0-1.1/)
  end
end
