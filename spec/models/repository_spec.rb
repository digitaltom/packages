require "rails_helper"

RSpec.describe Repository do
  it "reads the details of its signing key, if it has a readable one" do
    expect(described_class.new(signing_key: file_fixture("keys/opensuse.asc").read).signing_key_details.user_id).to start_with("openSUSE")
    expect(described_class.new(signing_key: "garbage").signing_key_details).to be_nil
    expect(described_class.new.signing_key_details).to be_nil
  end

  it "links its OBS project only if an openSUSE download server publishes it" do
    expect(described_class.new(project: "openSUSE:Factory", base_url: "https://download.opensuse.org/tumbleweed/repo/oss").obs_url)
      .to eq("https://build.opensuse.org/project/show/openSUSE:Factory")
    expect(described_class.new(project: "Packman", base_url: "https://ftp.gwdg.de/pub/linux/misc/packman/suse/openSUSE_Tumbleweed").obs_url).to be_nil
  end

  it "deletes its changelogs and advisories with it" do
    repository = described_class.create!(key: "tw", distribution: distribution("tumbleweed"), project: "openSUSE:Factory", name: "oss", base_url: "x")
    Changelog.create!(repo: "tw", source_rpm: "vim-1-1.src.rpm")
    Changelog.create!(repo: "other", source_rpm: "vim-1-1.src.rpm")
    Advisory.create!(repo: "tw", advisory_id: "a")

    repository.destroy

    expect(Changelog.pluck(:repo)).to eq([ "other" ])
    expect(Advisory.count).to eq(0)
  end

  describe "#sync_status" do
    let(:repository) { described_class.new(status: "ok", repomd_checksum: "a") }

    it "is ok when the published repomd.xml did not change" do
      expect(repository.sync_status("a")).to eq("ok")
    end

    it "needs a sync when the published repomd.xml changed" do
      expect(repository.sync_status("b")).to eq("needs sync")
    end

    it "is unknown when repomd.xml could not be read" do
      expect(repository.sync_status(nil)).to eq("unknown")
    end

    it "shows a new or failed repository as it is" do
      expect(described_class.new(status: "failed").sync_status("a")).to eq("failed")
      expect(described_class.new(status: "new").sync_status("a")).to eq("new")
    end

    it "shows a running import, and ignores a lock older than the timeout" do
      repository.locked_at = 5.minutes.ago
      expect(repository.sync_status("b")).to eq("syncing")

      repository.locked_at = 2.hours.ago
      expect(repository.sync_status("b")).to eq("needs sync")
    end
  end
end
