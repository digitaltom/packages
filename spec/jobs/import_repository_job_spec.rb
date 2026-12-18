require "rails_helper"

RSpec.describe ImportRepositoryJob do
  it "imports the repository, and does nothing for a deleted one" do
    repository = Repository.create!(key: "tw-oss", distribution: distribution("tumbleweed"), project: "openSUSE:Factory",
      name: "oss", base_url: "https://example.org/tw")
    import = instance_double(RepositoryImport, call: :imported)
    allow(RepositoryImport).to receive(:new).with(repository).and_return(import)

    described_class.perform_now(repository.id.to_s)
    described_class.perform_now(BSON::ObjectId.new.to_s)

    expect(import).to have_received(:call).once
  end
end
