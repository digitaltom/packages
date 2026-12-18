require "rails_helper"

RSpec.describe SyncRepositoriesJob do
  it "queues an import for each repository in the database, and does not read config/repositories.yml" do
    repository = Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory",
      name: "oss", base_url: "https://example.org/tw")

    described_class.perform_now

    expect(ImportRepositoryJob).to have_been_enqueued.with(repository.id.to_s).exactly(:once)
    expect(Repository.count).to eq(1)
  end
end
