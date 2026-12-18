require "rails_helper"
require "rake"

RSpec.describe "catalog:status" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  def capture_lines(strip: true)
    output = StringIO.new
    $stdout = output
    yield
    output.string.lines.map { strip ? it.strip : it }
  ensure
    $stdout = STDOUT
  end

  def repository(key, checksum, status: "ok", error: nil, distro: "tumbleweed")
    Repository.create!(key:, distribution: distribution(distro), project: key, name: "oss", base_url: "https://example.org/#{key}",
      status:, error:, repomd_checksum: checksum, package_count: 52_890,
      published_at: Time.utc(2026, 12, 17, 8), imported_at: Time.utc(2026, 12, 17, 9))
  end

  it "shows which repositories need a sync, and when each was published and imported, by distribution" do
    distribution("tumbleweed")
    distribution("leap-16.0").update!(position: 1, end_of_life: "2099-12-31")
    repository("aaa-leap", "a", distro: "leap-16.0")
    repository("current", "a")
    repository("changed", "a")
    repository("offline", "a")
    repository("broken", "a", status: "failed", error: "Repodata::Error: GET returned 404")
    allow(Repodata).to receive(:repomd) do |url|
      raise Repodata::Error, "GET returned 503" if url.end_with?("offline")

      changed = url.end_with?("changed")
      instance_double(Repodata::RepomdFile, checksum: changed ? "b" : "a", published_at: changed ? Time.utc(2026, 12, 17, 10) : nil)
    end

    lines = capture_lines { Rake::Task["catalog:status"].execute }

    expect(lines[0].split(/\s{2,}/)).to eq([ "REPOSITORY", "PACKAGES", "UPDATED AT", "SYNCED AT", "STATUS" ])
    expect(lines[1..2]).to eq([ "", "openSUSE Tumbleweed" ])
    expect(lines[3].split(/\s{2,}/)).to eq([ "broken", "52890", "2026-12-17T08:00:00Z", "2026-12-17T09:00:00Z",
      "failed: Repodata::Error: GET returned 404" ])
    expect(lines[4].split(/\s{2,}/)).to eq([ "changed", "52890", "2026-12-17T10:00:00Z", "2026-12-17T09:00:00Z", "needs sync" ])
    expect(lines[5].split(/\s{2,}/).values_at(0, -1)).to eq([ "current", "ok" ])
    expect(lines[6].split(/\s{2,}/).values_at(0, -1)).to eq([ "offline", "unknown" ])
    expect(lines[7..8]).to eq([ "", "openSUSE Leap 16.0 (supported until 2099-12-31)" ])
    expect(lines[9]).to start_with("aaa-leap")
    expect(lines.size).to eq(10)
  end

  it "makes the first column as wide as the longest repository key" do
    repository("short", "a")
    repository("a-repository-key-that-is-longer-than-26-characters", "a")
    allow(Repodata).to receive(:repomd).and_return(instance_double(Repodata::RepomdFile, checksum: "a", published_at: nil))

    header, *rows = capture_lines(strip: false) { Rake::Task["catalog:status"].execute }.grep(/PACKAGES|52890/)

    expect(rows.size).to eq(2)
    expect(rows.map { it.index("52890") + "52890".length }).to all(eq(header.index("PACKAGES") + "PACKAGES".length))
  end
end
