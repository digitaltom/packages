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

  it "opens the patch advisory or the changelog of an update, one at a time, and filters the updates by distribution" do
    Repository.create!(key: "leap161-oss", distribution: distribution("leap-16.1"), project: "leap161", name: "oss", base_url: "https://example.org/leap161")
    Package.create!(name: "curl", builds: [ { repo: "leap161-oss", distro: "leap-16.1", arch: "x86_64", version: "8.0", release: "1",
      source_rpm: "curl-8.0-1.src.rpm" } ])
    Changelog.create!(repo: "leap161-oss", source_rpm: "curl-8.0-1.src.rpm", entries: [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Fix the proxy" } ])
    Advisory.create!(repo: "leap161-oss", advisory_id: "openSUSE-RU-2026:0001-1", title: "Recommended update for curl", description: "Fixes a crash",
      issued_at: 1.day.ago, packages: [ { "name" => "curl", "arch" => "x86_64", "version" => "8.0", "release" => "1" } ])
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "leap", name: "oss", base_url: "https://example.org/leap")
    Advisory.create!(repo: "leap-oss", advisory_id: "leap-1", title: "Recommended update for nano", issued_at: 1.day.ago)

    visit root_path

    advisory, changelog = [ "Patch advisory", "Changelog" ].map { find(".updates summary", text: it) }
    expect([ advisory, changelog ].map { it.evaluate_script("this.getBoundingClientRect().top") }.uniq.size).to eq(1)
    # Turbo loads the text only when its toggle opens.
    expect(page).to have_no_css("pre", text: "Fixes a crash", visible: :all)
    advisory.click
    expect(page).to have_text("Fixes a crash")
    changelog.click
    expect(page).to have_text("Fix the proxy")
    expect(page).to have_no_text("Fixes a crash")

    select "openSUSE Leap 16.0", from: "updates"
    expect(page).to have_text("Recommended update for nano")
    expect(page).to have_no_text("Recommended update for curl")
    visit root_path
    expect(page).to have_select("updates", selected: "openSUSE Leap 16.0")
    expect(page).to have_no_text("Recommended update for curl")
  end

  it "fits each screen width, and on a tablet shows the detail pane directly below the selected result" do
    fits = -> { expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true) }
    page.current_window.resize_to(320, 900)
    visit root_path(q: "editor")
    expect(page).to have_css(".detail h2")
    fits.call
    expect(page).to have_css(".top nav", visible: :hidden)
    expect(page).to have_css(".search-field .count", exact_text: "2")
    within(".results") { click_on "vim" }
    expect(page).to have_css(".result-list li:has(> a[aria-current]) .detail h2", text: "vim")
    fits.call

    page.current_window.resize_to(800, 900)
    expect(page).to have_css(".top nav", exact_text: "1 distribution and 1 repository")
    expect(page).to have_css(".search-field .count", exact_text: "2 packages")
    expect(page).to have_css(".result-list .detail h2", text: "vim")
    fits.call

    page.current_window.resize_to(1400, 1000)
    expect(page).to have_css(".top nav", exact_text: "Search across 1 distribution and 1 repository")
    expect(page).to have_css(".split > turbo-frame .detail h2", text: "vim")
    expect(page).to have_no_css(".result-list .detail")
  end

  describe "a click in a long result list" do
    before { 40.times { Package.create!(name: format("tool-%02d", it), builds: [ { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64" } ]) } }

    it "scrolls up to the detail pane beside the results" do
      pane_top = -> { find("#package").evaluate_script("this.getBoundingClientRect().top") }
      visit root_path(q: "tool")
      expect(page).to have_css(".detail h2", text: "tool-00")

      page.scroll_to(find(".results a", text: "tool-39"), align: :center)
      expect(pane_top.call).to be < 0
      find(".results a", text: "tool-39").click
      expect(page).to have_css(".detail h2", text: "tool-39")
      page.document.synchronize { raise Capybara::ExpectationNotMet, "pane is above the window" if pane_top.call < -1 }
    end

    it "does not scroll while the results stack" do
      page.current_window.resize_to(800, 900)
      visit root_path(q: "tool")
      expect(page).to have_css(".detail h2", text: "tool-00")

      link = find(".results a", text: "tool-38")
      page.scroll_to(link, align: :center)
      link_top = -> { link.evaluate_script("this.getBoundingClientRect().top") }
      top = link_top.call
      link.click
      expect(page).to have_css(".result-list li:has(> a[aria-current]) .detail h2", text: "tool-38")
      # The pane left the first result, above the window, but the clicked result stays in its place.
      expect(link_top.call).to be_within(1).of(top)
    end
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
    expect(page).to have_css(".repo-group", text: /openSUSE Tumbleweed\s+9.1-1.1 · 1 day ago\s+x86_64\s+sudo zypper install vim\s+Repository\s+tumbleweed-oss\s+official/)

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
    expect(page).to have_css(".landing", text: "Search openSUSE packages")
    expect(page).to have_no_css(".results")
    expect(page).to have_css(".search-field .count", text: "", exact_text: true)
  end

  it "opens an update of the landing page as a search with its own address" do
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "leap", name: "oss", base_url: "https://example.org/leap")
    Package.named("vim").builds.create!(repo: "leap-oss", distro: "leap-16.0", arch: "aarch64", version: "8.0", release: "2.1", tier: "official")
    Advisory.create!(repo: "leap-oss", advisory_id: "openSUSE-SU-2026:0001-1", severity: "important",
      title: "Security update for vim", issued_at: 1.day.ago, packages: [ { "name" => "vim", "arch" => "aarch64" } ])
    visit root_path

    click_on "Security update for vim"

    expect(page).to have_css(".detail h2", text: "vim")
    expect(page).to have_current_path(root_path(arch: "aarch64", distro: "leap-16.0", pkg: "vim", q: "vim"))
    expect(page).to have_field("q", with: "vim")
    expect(page).to have_select("arch", selected: "aarch64")
    expect(page).to have_css(".detail .facts", text: /Version\s+8.0-2.1/)
  end
end
