require "rails_helper"

RSpec.describe "Repository page" do
  it "copies the zypper commands to the clipboard" do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", public_url: "https://mirror.example.org/tw")
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")
    visit repository_path("tumbleweed-oss")
    # Headless Chrome cannot read the clipboard back, so the spec records what the page writes.
    page.execute_script("navigator.clipboard.writeText = (text) => { window.copied = text; return Promise.resolve() }")

    click_button "Copy"

    expect(page).to have_button("Copied")
    expect(page).to have_css(".copy .icon-check")
    expect(page.evaluate_script("window.copied"))
      .to eq("sudo zypper addrepo --refresh https://mirror.example.org/tw tumbleweed-oss\nsudo zypper refresh")
    expect(page).to have_button("Copy", wait: 3)
  end

  it "selects the commands where the browser does not allow copying" do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw")
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")
    visit repository_path("tumbleweed-oss")
    page.execute_script("navigator.clipboard.writeText = () => Promise.reject(new Error('not allowed'))")

    click_button "Copy"

    expect(page).to have_button("Press Ctrl+C")
    expect(page.evaluate_script("getSelection().toString()")).to start_with("sudo zypper addrepo")
  end

  it "shows the count of the filtered packages in the filter field" do
    Repository.create!(key: "tumbleweed-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw")
    allow(Repodata).to receive(:repomd).and_raise(Repodata::Error, "down")
    Package.create!(name: "vim", builds: [ { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64" } ])
    Package.create!(name: "emacs", builds: [ { repo: "tumbleweed-oss", distro: "tumbleweed", arch: "x86_64" } ])
    visit repository_path("tumbleweed-oss")
    expect(page).to have_css(".search-field #package-count", text: "2 packages")

    fill_in "Filter packages by name", with: "vim"

    expect(page).to have_css(".search-field #package-count", text: "1 package")
    expect(page).to have_no_link("emacs")
  end
end
