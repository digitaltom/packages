require "rails_helper"

RSpec.describe SyncRepositoriesJob do
  let!(:tumbleweed) do
    Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory",
      name: "oss", base_url: "https://example.org/tw")
  end
  let!(:leap) do
    Repository.create!(key: "leap-oss", distribution: distribution("leap-16.0"), project: "openSUSE:Leap:16.0",
      name: "oss", base_url: "https://example.org/leap")
  end

  it "queues an import for each repository except Tumbleweed, and does not read config/repositories.yml" do
    described_class.perform_now

    expect(ImportRepositoryJob).to have_been_enqueued.with(leap.id.to_s).exactly(:once)
    expect(ImportRepositoryJob).not_to have_been_enqueued.with(tumbleweed.id.to_s)
    expect(Repository.count).to eq(2)
  end

  it "queues only the repositories of the given distribution" do
    described_class.perform_now("tumbleweed")

    expect(ImportRepositoryJob).to have_been_enqueued.with(tumbleweed.id.to_s).exactly(:once)
    expect(ImportRepositoryJob).not_to have_been_enqueued.with(leap.id.to_s)
  end

  it "has a schedule entry for each distribution in SLOW_DISTROS" do
    args = YAML.load_file(Rails.root.join("config/schedule.yml")).values.map { it["args"] }
    expect(args.compact.flatten).to match_array(described_class::SLOW_DISTROS)
  end
end
