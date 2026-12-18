require "rails_helper"

RSpec.describe Repodata do
  let(:fixture) { file_fixture("repodata/primary.xml") }

  def packages(path) = File.open(path, "rb") { described_class.to_enum(:each_package, it, path.to_s).to_a }

  describe ".each_package" do
    it "reads binary packages and skips source packages" do
      packages = packages(fixture)

      expect(packages.map { [ it[:name], it[:arch], it[:version] ] }).to eq([
        [ "vim", "x86_64", "9.1.1" ], [ "vim", "x86_64", "9.1.2" ],
        [ "vim-data", "noarch", "9.1.2" ], [ "python3.13-dollar", "noarch", "1.0" ]
      ])
      expect(packages.first).to include(
        epoch: 0, release: "1.1", summary: "Vi IMproved", license: "MIT",
        url: "https://example.org/vim", build_time: 1_700_000_000, location: "x86_64/vim-9.1.1-1.1.x86_64.rpm"
      )
    end

    it "reads gzip and zstd files" do
      Dir.mktmpdir do |dir|
        gz = File.join(dir, "primary.xml.gz")
        Zlib::GzipWriter.open(gz) { it.write(fixture.read) }
        zst = File.join(dir, "primary.xml.zst")
        File.binwrite(zst, Zstd.compress(fixture.read))

        expect(packages(gz)).to eq(packages(fixture))
        expect(packages(zst)).to eq(packages(fixture))
      end
    end

    it "reads the end of support that a release package declares" do
      packages = described_class.to_enum(:each_package, StringIO.new(release_xml([ "16.0", "1.1", "2027-11-30" ])), "primary.xml").to_a

      expect(packages.map { it.values_at(:name, :end_of_life) }).to eq([ [ "Leap-release", "2027-11-30" ] ])
    end

    it "reads a file without line breaks" do
      Dir.mktmpdir do |dir|
        flat = File.join(dir, "primary.xml")
        File.write(flat, fixture.read.gsub(/>\s*\n\s*</, "><"))

        expect(packages(flat)).to eq(packages(fixture))
      end
    end
  end

  describe Repodata::LineFilter do
    it "drops the lines with only one dependency or one file, also across chunks and in small reads" do
      xml = <<~XML
        <format>
          <rpm:license>MIT</rpm:license>
          <rpm:provides>
            <rpm:entry name="vim" flags="EQ" ver="9.1"/>
            <rpm:entry name="product-endoflife()" flags="EQ" ver="2027%2D11%2D30"/>
          </rpm:provides>
          <file>/usr/bin/vim</file>
          <file type="dir">/usr/share/vim</file>
          <rpm:entry name="a"/><rpm:entry name="b"/>
        </format>
      XML
      stub_const("Repodata::LineFilter::CHUNK", 7)
      filter = described_class.new(StringIO.new(xml))
      output = +""
      while (chunk = filter.read(5))
        output << chunk
      end

      expect(output).to eq(<<~XML)
        <format>
          <rpm:license>MIT</rpm:license>
          <rpm:provides>
            <rpm:entry name="product-endoflife()" flags="EQ" ver="2027%2D11%2D30"/>
          </rpm:provides>
          <rpm:entry name="a"/><rpm:entry name="b"/>
        </format>
      XML
    end
  end

  describe ".each_remote_package" do
    let(:body) { fixture.read }
    let(:url) { "https://example.org/repodata/primary.xml" }

    def stub_body(*chunks)
      response = instance_double(Net::HTTPOK)
      chunks.inject(allow(response).to(receive(:read_body))) { |stub, chunk| stub.and_yield(chunk) }
      allow(described_class).to receive(:request).with(url).and_yield(response)
    end

    it "parses while it downloads and reports the bytes received" do
      stub_body(body[0, 1000], body[1000..])
      received = []

      packages = described_class.to_enum(:each_remote_package, url, checksum_type: "sha256",
        checksum: Digest::SHA256.hexdigest(body), progress: ->(bytes) { received << bytes }).to_a

      expect(packages).to eq(packages(fixture))
      expect(received).to eq([ 1000, body.bytesize ])
    end

    it "fails after the parse when the checksum does not match" do
      stub_body(body)
      parsed = 0

      expect { described_class.each_remote_package(url, checksum_type: "sha512", checksum: "bad") { parsed += 1 } }
        .to raise_error(Repodata::Error, /checksum mismatch/)
      expect(parsed).to eq(4)
    end

    it "reports a failed download, not the parse error that the cut file causes" do
      allow(described_class).to receive(:request).with(url).and_raise(Repodata::Error, "GET #{url} returned 404")

      expect { described_class.each_remote_package(url, checksum_type: "sha256", checksum: "x") { } }
        .to raise_error(Repodata::Error, /returned 404/)
    end

    it "stops the download when the parse fails" do
      stub_body("<metadata><package></wrong>", "x" * 3_000_000)

      expect { described_class.each_remote_package(url, checksum_type: "sha256", checksum: "x") { } }
        .to raise_error(Repodata::Error, /invalid primary.xml/)
    end
  end

  describe ".request" do
    it "yields a successful response and raises on any other" do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:start).and_yield(http)
      ok = Net::HTTPOK.new("1.1", "200", "OK")
      allow(http).to receive(:request_get).with("/a?b=1").and_yield(ok)

      expect { |block| described_class.request("https://example.org/a?b=1", &block) }.to yield_with_args(ok)

      allow(http).to receive(:request_get).with("/a").and_yield(Net::HTTPNotFound.new("1.1", "404", "Not Found"))
      expect { described_class.request("https://example.org/a") { } }
        .to raise_error(Repodata::Error, "GET https://example.org/a returned 404")
    end
  end

  describe ".exist?" do
    it "is true for a successful answer, false for 404, and raises on any other" do
      http = instance_double(Net::HTTP)
      allow(Net::HTTP).to receive(:start).with("example.org", 443, use_ssl: true, open_timeout: 15, read_timeout: 30).and_yield(http)
      allow(http).to receive(:request_head).with("/ok").and_return(Net::HTTPOK.new("1.1", "200", "OK"))
      allow(http).to receive(:request_head).with("/missing").and_return(Net::HTTPNotFound.new("1.1", "404", "Not Found"))
      allow(http).to receive(:request_head).with("/down").and_return(Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable"))

      expect(described_class.exist?("https://example.org/ok")).to be(true)
      expect(described_class.exist?("https://example.org/missing")).to be(false)
      expect { described_class.exist?("https://example.org/down") }
        .to raise_error(Repodata::Error, "HEAD https://example.org/down returned 503")
    end
  end

  describe ".repomd" do
    it "returns the location and checksum of primary.xml" do
      body = file_fixture("repodata/repomd.xml").read
      response = instance_double(Net::HTTPOK)
      allow(response).to receive(:read_body).and_yield(body)
      allow(described_class).to receive(:request).with("https://example.org/repo/repodata/repomd.xml").and_yield(response)

      expect(described_class.repomd("https://example.org/repo")).to have_attributes(
        checksum: Digest::SHA256.hexdigest(body), primary_href: "repodata/abc123-primary.xml.zst",
        primary_checksum_type: "sha512", primary_checksum: "abc123", primary_size: 4242,
        published_at: Time.at(1_700_000_500).utc
      )
    end
  end
end
