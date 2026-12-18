require "rails_helper"

RSpec.describe "Home page" do
  before do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", status: "ok", repomd_checksum: "old", package_count: 52_890,
      arches: %w[noarch x86_64], imported_at: 1.hour.ago, published_at: 2.hours.ago)
    allow(Repodata).to receive(:repomd).and_return(Repodata::RepomdFile.new(checksum: "new", primary_href: "p", primary_checksum_type: "sha256",
      primary_checksum: "x", primary_size: 1, published_at: 1.hour.ago))
    Package.create!(name: "vim", summary: "Vi IMproved", builds: [
      { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64", version: "9.1", release: "1.1", build_time: 1.day.ago }
    ])
    Package.create!(name: "nano", summary: "Small text editor", builds: [ { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64" } ])
  end

  it "shows the repository status and searches while the user types" do
    visit distributions_path

    within("turbo-frame#repositories") do
      expect(page).to have_css(".repo-list li", text: /tumbleweed-oss\s+needs sync\s+52,890 packages · published about 1 hour ago · synced about 1 hour ago/)
    end

    visit root_path
    fill_in "q", with: "vim"

    within("turbo-frame#results") do
      expect(page).to have_css(".detail h2", text: "vim")
      expect(page).to have_css(".detail .facts", text: /Version\s+9.1-1.1\s+Repository\s+tumbleweed-oss/)
      expect(page).to have_no_text("nano")
    end
    expect(page).to have_current_path(/[?&]q=vim/)

    within(".detail") { click_on "vim" }
    expect(page).to have_css("h1", text: "vim")
    expect(page).to have_css(".repo-group", text: /openSUSE Tumbleweed\s+9.1-1.1\s+tumbleweed-oss\s+released 1 day ago · x86_64/)

    click_on "tumbleweed-oss"
    expect(page).to have_css("h1", text: "tumbleweed-oss")

    visit root_path(q: "")
    expect(page).to have_css(".detail h2", text: "nano")
    within(".results") { click_on "vim" }
    expect(page).to have_css(".detail h2", text: "vim")
    expect(page).to have_css(".results a[aria-current]", count: 1, text: "vim")
    expect(page).to have_current_path(/[?&]pkg=vim/)

    visit root_path(q: "vim")
    click_on "Clear search"
    expect(page).to have_field("q", with: "")
    expect(page).to have_css(".results", text: "nano")
  end
end
