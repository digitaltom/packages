require "rails_helper"

RSpec.describe Build do
  it "links the source package on OBS, only for openSUSE:Factory and the devel projects" do
    url = ->(project, tier, source_rpm = "vim-9.2-1.src.rpm") { described_class.new(source_rpm:).obs_url(Repository.new(project:, tier:)) }

    expect(url.("openSUSE:Factory", "official")).to eq("https://build.opensuse.org/package/show/openSUSE:Factory/vim")
    expect(url.("editors", "devel")).to eq("https://build.opensuse.org/package/show/editors/vim")
    expect(url.("openSUSE:Leap:16.0", "official")).to be_nil
    expect(url.("Packman", "third-party")).to be_nil
    expect(url.("openSUSE:Factory", "official", nil)).to be_nil
    expect(described_class.new(source_rpm: "vim-9.2-1.src.rpm").obs_url(nil)).to be_nil
  end

  it "finds the advisories of its repository for its package, newest first" do
    Advisory.create!(repo: "tw", advisory_id: "old", issued_at: 2.days.ago, packages: [ { "name" => "vim" } ])
    Advisory.create!(repo: "tw", advisory_id: "new", issued_at: 1.day.ago, packages: [ { "name" => "vim" } ])
    Advisory.create!(repo: "other", advisory_id: "other-repo", packages: [ { "name" => "vim" } ])
    Advisory.create!(repo: "tw", advisory_id: "other-package", packages: [ { "name" => "emacs" } ])

    expect(described_class.new(name: "vim", repo: "tw").advisories.map(&:advisory_id)).to eq(%w[new old])
  end
end
