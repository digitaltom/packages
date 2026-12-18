require "rails_helper"

RSpec.describe RpmVersion do
  [
    [ "1.0", "1.0", 0 ], [ "1.10", "1.9", 1 ], [ "1.0", "1.0.1", -1 ], [ "1.0a", "1.0", 1 ], [ "1.0", "1.0a", -1 ],
    [ "16.0+leap", "16.0", 1 ], [ "1.0~rc1", "1.0", -1 ], [ "1.0~rc1", "1.0~rc2", -1 ], [ "1.0^git1", "1.0", 1 ],
    [ "1.0^git1", "1.0.1", -1 ], [ "1.0^git1", "1.0^git2", -1 ], [ "lp156.417.4.1", "lp156.416.2", 1 ], [ "007", "7", 0 ], [ "1.a", "1.1", -1 ],
    [ "2.0.1a", "2.0.1", 1 ], [ "a", "b", -1 ], [ "1_0", "1.0", 0 ]
  ].each do |one, two, result|
    it "compares #{one} with #{two} as #{result}" do
      expect(described_class.compare(one, two)).to eq(result)
      expect(described_class.compare(two, one)).to eq(-result)
    end
  end

  it "compares the epoch first, then the version and the release" do
    expect(described_class.compare_evr([ 1, "1.0", "1" ], [ 0, "2.0", "1" ])).to eq(1)
    expect(described_class.compare_evr([ 0, "16.0+leap", "lp160.264.1" ], [ 0, "16.0", "lp160.281.1" ])).to eq(1)
    expect(described_class.compare_evr([ 0, "15.6", "lp156.417.4.1" ], [ 0, "15.6", "lp156.416.2" ])).to eq(1)
  end
end
