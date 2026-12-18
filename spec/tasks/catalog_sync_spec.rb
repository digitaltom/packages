require "rails_helper"
require "rake"

RSpec.describe "catalog:sync" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  before do
    %w[aaa bbb].each do |key|
      Repository.create!(key:, distribution: distribution("tumbleweed"), project: key, name: "oss", base_url: "https://example.org/#{key}")
    end
  end

  def sync(*keys) = Rake::Task["catalog:sync"].execute(Rake::TaskArguments.new([ :key ], keys))

  it "imports the given repositories" do
    allow(RepositoryImport).to receive(:new).and_return(instance_double(RepositoryImport, call: :unchanged))

    expect { sync("bbb") }.to output(/syncing 1 repository\n.*done in [\d.]+s: 1 unchanged\n\z/).to_stdout
    expect(RepositoryImport).to have_received(:new).once.with(having_attributes(key: "bbb"), force: false, logger: anything)
  end

  it "imports all repositories and exits with 1 when one fails" do
    allow(RepositoryImport).to receive(:new) do |repository, **|
      import = instance_double(RepositoryImport)
      if repository.key == "aaa"
        allow(import).to receive(:call).and_raise(Repodata::Error)
      else
        allow(import).to receive(:call).and_return(:imported)
      end
      import
    end

    expect { sync }.to raise_error(SystemExit) { expect(it.status).to eq(1) }
      .and output(/syncing 2 repositories\n.*: 1 failed, 1 imported\n\z/).to_stdout
  end

  it "rejects an unknown key" do
    expect { sync("zzz") }.to raise_error(SystemExit).and output("Unknown repository: zzz. Valid keys: aaa, bbb\n").to_stderr
  end
end
