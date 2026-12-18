require "rails_helper"
require "rake"

RSpec.describe "catalog:sync" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  before do
    %w[aaa bbb].each do |key|
      Repository.create!(key:, distribution: distribution("tumbleweed"), project: key, name: "oss", base_url: "https://example.org/#{key}",
        package_count: 2)
    end
  end

  def capture_stdout
    output = StringIO.new
    $stdout = output
    yield
    output.string
  ensure
    $stdout = STDOUT
  end

  def sync(*keys) = Rake::Task["catalog:sync"].execute(Rake::TaskArguments.new([ :key ], keys))

  it "imports the given repositories" do
    allow(RepositoryImport).to receive(:new) { |repository, **| instance_double(RepositoryImport, repository:, call: :unchanged, stats: nil) }

    Package.create!(name: "vim")

    expect { sync("bbb") }.to output(/syncing 1 repository\n.*done in [\d.]+s: 1 unchanged\n\n/).to_stdout
    expect(RepositoryImport).to have_received(:new).once.with(having_attributes(key: "bbb"), force: false, logger: anything)
  end

  it "imports all repositories and exits with 1 when one fails" do
    allow(RepositoryImport).to receive(:new) do |repository, **|
      import = instance_double(RepositoryImport, repository:, stats: nil)
      if repository.key == "aaa"
        allow(import).to receive(:call).and_raise(Repodata::Error)
      else
        allow(import).to receive(:call).and_return(:imported)
      end
      import
    end

    expect { sync }.to raise_error(SystemExit) { expect(it.status).to eq(1) }
      .and output(/syncing 2 repositories\n.*: 1 failed, 1 imported\n/).to_stdout
  end

  it "shows a summary of each repository and the totals" do
    stats = { downloaded: 2048, packages_added: 3, packages_removed: 1, builds_added: 5, builds_removed: 2 }
    allow(RepositoryImport).to receive(:new) do |repository, **|
      imported = repository.key == "aaa"
      instance_double(RepositoryImport, repository:, call: imported ? :imported : :unchanged, stats: (stats if imported))
    end
    Package.create!(name: "vim")

    lines = capture_stdout { sync }.lines.map(&:rstrip)

    expect(lines.last(6).map(&:split)).to eq([
      %w[REPOSITORY RESULT PACKAGES DOWNLOAD +PACKAGES -PACKAGES +BUILDS -BUILDS],
      %w[aaa imported 2 2 KB 3 1 5 2],
      %w[bbb unchanged 2],
      %w[total 4 2 KB 3 1 5 2],
      [],
      %w[1 package in the catalog]
    ])
  end

  it "rejects an unknown key" do
    expect { sync("zzz") }.to raise_error(SystemExit).and output("Unknown repository: zzz. Valid keys: aaa, bbb\n").to_stderr
  end
end
