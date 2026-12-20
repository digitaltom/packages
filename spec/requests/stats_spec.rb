require "rails_helper"

RSpec.describe "Statistics" do
  it "shows the totals of the catalog, and loads the repositories in a lazy Turbo Frame" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", status: "ok", package_count: 52_890, imported_at: 1.hour.ago)
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", status: "failed", package_count: 1_000, locked_at: 1.minute.ago)
    Repository.create!(key: "leap-update", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0:Update", name: "update",
      base_url: "https://example.org/leap-update")
    Package.create!(name: "vim")

    get stats_path

    expect(response.body).to include("<dd>1</dd>", "<dd>53,890</dd>", "<dd>2</dd>",
      %(<span class="status new">1 new</span>), %(<span class="status ok">1 ok</span>), %(<span class="status syncing">1 syncing</span>),
      "1 hour ago", %(src="/repositories"))
    expect(response.body).to match(%r{<dt>Database size</dt>\n<dd>[\d.]+ [KMG]B</dd>})
  end

  it "says never without a sync" do
    get stats_path

    expect(response.body).to include("<dd>never</dd>")
  end
end
