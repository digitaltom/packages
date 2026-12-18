require "rails_helper"

RSpec.describe Build do
  it "finds the advisories of its repository for its package, newest first" do
    Advisory.create!(repo: "tw", advisory_id: "old", issued_at: 2.days.ago, packages: [ { "name" => "vim" } ])
    Advisory.create!(repo: "tw", advisory_id: "new", issued_at: 1.day.ago, packages: [ { "name" => "vim" } ])
    Advisory.create!(repo: "other", advisory_id: "other-repo", packages: [ { "name" => "vim" } ])
    Advisory.create!(repo: "tw", advisory_id: "other-package", packages: [ { "name" => "emacs" } ])

    expect(described_class.new(name: "vim", repo: "tw").advisories.map(&:advisory_id)).to eq(%w[new old])
  end
end
