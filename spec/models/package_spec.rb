require "rails_helper"

RSpec.describe Package do
  # Mongoid finds an index by the name that it makes from the key, so a custom name on the text index gets the index dropped.
  it "keeps all its indexes on remove_undefined_indexes" do
    expect(Mongoid::Tasks::Database.undefined_indexes([ described_class ])).to be_empty
  end

  describe ".tokens_for" do
    it "splits the name and adds the suffixes of each part" do
      expect(described_class.tokens_for("LibreOffice-writer")).to eq(
        %w[libreoffice ibreoffice breoffice reoffice eoffice office ffice fice ice writer riter iter ter]
      )
    end

    it "keeps short parts whole" do
      expect(described_class.tokens_for("vim.x_y+zz")).to eq(%w[vim x y zz])
    end
  end
end
