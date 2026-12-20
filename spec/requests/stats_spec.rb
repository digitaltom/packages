require "rails_helper"

RSpec.describe "Statistics" do
  # The page reads the cron jobs from Redis.
  before { allow(Sidekiq::Cron::Job).to receive(:all).and_return([]) }

  it "shows the totals of the catalog, and loads the repositories in a lazy Turbo Frame" do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss",
      base_url: "https://example.org/tw", status: "ok", package_count: 52_890, imported_at: 1.hour.ago)
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0", name: "oss",
      base_url: "https://example.org/leap", status: "failed", package_count: 1_000, locked_at: 1.minute.ago)
    Repository.create!(key: "leap-update", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0:Update", name: "update",
      base_url: "https://example.org/leap-update")
    Package.create!(name: "vim")
    distribution(Distribution::ANY)

    get stats_path

    expect(response.body).to include("<dd>1</dd>", "<dd>53,890</dd>", "<dd>2</dd>",
      %(<span class="status new">1 new</span>), %(<span class="status ok">1 ok</span>), %(<span class="status syncing">1 syncing</span>),
      "1 hour ago", %(src="/repositories"))
    expect(response.body).to match(%r{<dt>Database size</dt>\n<dd>[\d.]+ [KMG]B</dd>})
    expect(response.body).not_to include("Scheduled jobs")
  end

  it "shows when each scheduled job ran last and runs next" do
    allow(Sidekiq::Cron::Job).to receive(:all).and_return([
      Sidekiq::Cron::Job.new(name: "sync_tumbleweed", cron: "15 */6 * * *", class: "SyncRepositoriesJob", last_enqueue_time: "",
        fetch_missing_args: false),
      Sidekiq::Cron::Job.new(name: "sync_repositories", cron: "*/30 * * * *", class: "SyncRepositoriesJob",
        last_enqueue_time: 10.minutes.ago.utc.to_s, fetch_missing_args: false)
    ])

    get stats_path

    expect(response.body).to include("<h2>Scheduled jobs</h2>")
    expect(response.body).to match(%r{<dt>Sync repositories</dt>\n<dd>\nlast <time [^>]+>10 minutes ago</time> · next <time [^>]+>in \d+ minutes?</time>})
    expect(response.body).to match(%r{<dt>Sync tumbleweed</dt>\n<dd>\nlast never · next <time [^>]+>(in about \d+ hours?|in \d+ minutes?)</time>})
  end

  it "says never without a sync" do
    get stats_path

    expect(response.body).to include("<dd>never</dd>")
  end
end
