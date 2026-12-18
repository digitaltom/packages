require "rails_helper"

RSpec.describe Repository do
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
