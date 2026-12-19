require "rails_helper"

RSpec.describe Advisory do
  it "finds the changelog of the build that each advisory released, in its repository" do
    Package.create!(name: "vim", builds: [
      { repo: "tw", version: "9.2", release: "1", source_rpm: "vim-9.2-1.src.rpm" },
      { repo: "tw", version: "9.1", release: "1", source_rpm: "vim-9.1-1.src.rpm" },
      { repo: "leap", version: "9.2", release: "1", source_rpm: "vim-9.2-1.src.rpm" }
    ])
    entries = [ { "author" => "Ann", "date" => Time.utc(2026, 3, 4), "text" => "- Fix" } ]
    released = Changelog.create!(repo: "tw", source_rpm: "vim-9.2-1.src.rpm", entries:)
    Changelog.create!(repo: "leap", source_rpm: "vim-9.2-1.src.rpm", entries:)
    # A changelog without entries counts as none.
    Changelog.create!(repo: "tw", source_rpm: "vim-9.1-1.src.rpm")
    match = described_class.new(repo: "tw", packages: [ { "name" => "Vim", "version" => "9.2", "release" => "1" } ])
    other_version = described_class.new(repo: "tw", packages: [ { "name" => "vim", "version" => "9.3", "release" => "1" } ])
    unknown = described_class.new(repo: "tw", packages: [ { "name" => "emacs", "version" => "30", "release" => "1" } ])
    empty = described_class.new(repo: "tw")
    no_entries = described_class.new(repo: "tw", packages: [ { "name" => "vim", "version" => "9.1", "release" => "1" } ])

    expect(described_class.changelogs([ match, other_version, unknown, empty, no_entries ])).to eq(match => released)
  end
end
