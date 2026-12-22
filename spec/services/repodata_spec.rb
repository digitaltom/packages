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

    it "reads the checksum, source RPM, vendor, group, sizes and the listed files in /etc and the bin directories, without directories" do
      expect(packages(fixture).first).to include(
        checksum: "p1", checksum_type: "sha256", source_rpm: "vim-9.1.1-1.1.src.rpm", vendor: "openSUSE",
        group: "Productivity/Editors/Other", package_size: 1000, installed_size: 3000, files: [ "/usr/bin/vim", "/etc/vimrc.local" ]
      )
      expect(packages(fixture).last).not_to include(:files)
    end

    it "reads an empty source RPM, vendor and group, and the group Unspecified, as nil" do
      xml = fixture.read.sub("<rpm:group>Productivity/Editors/Other</rpm:group>", "<rpm:group>Unspecified</rpm:group>")
      expect(described_class.to_enum(:each_package, StringIO.new(xml), "primary.xml").first).to include(group: nil)

      xml = fixture.read.sub("<rpm:vendor>openSUSE</rpm:vendor>", "<rpm:vendor/>")
        .sub("<rpm:sourcerpm>vim-9.1.1-1.1.src.rpm</rpm:sourcerpm>", "<rpm:sourcerpm></rpm:sourcerpm>")
        .sub("<rpm:group>Productivity/Editors/Other</rpm:group>", "<rpm:group/>")

      expect(described_class.to_enum(:each_package, StringIO.new(xml), "primary.xml").first)
        .to include(vendor: nil, source_rpm: nil, group: nil)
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
    it "drops the lines with only one dependency, also across chunks and in small reads" do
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
          <file>/usr/bin/vim</file>
          <file type="dir">/usr/share/vim</file>
          <rpm:entry name="a"/><rpm:entry name="b"/>
        </format>
      XML
    end
  end

  describe ".each_remote_package" do
    let(:body) { fixture.read }
    let(:url) { "https://example.org/repodata/primary.xml" }

    def stub_body(*chunks) = stub_download(url, *chunks)
    def file(checksum = Digest::SHA256.hexdigest(body)) = data_file("repodata/primary.xml", body, checksum:)

    it "parses while it downloads and reports the bytes received" do
      stub_body(body[0, 1000], body[1000..])
      received = []

      packages = described_class.to_enum(:each_remote_package, "https://example.org", file, progress: ->(bytes) { received << bytes }).to_a

      expect(packages).to eq(packages(fixture))
      expect(received).to eq([ 1000, body.bytesize ])
    end

    it "fails after the parse when the checksum does not match" do
      stub_body(body)
      parsed = 0

      expect { described_class.each_remote_package("https://example.org", file("bad")) { parsed += 1 } }
        .to raise_error(Repodata::Error, /checksum mismatch/)
      expect(parsed).to eq(4)
    end

    it "reports a failed download, not the parse error that the cut file causes" do
      allow(described_class).to receive(:request).with(url).and_raise(Repodata::Error, "GET #{url} returned 404")

      expect { described_class.each_remote_package("https://example.org", file("x")) { } }
        .to raise_error(Repodata::Error, /returned 404/)
    end

    it "stops the download when the parse fails" do
      body = "<metadata><package></wrong>" + ("x" * 3_000_000)
      stub_body(body[0, 27], body[27..])

      expect { described_class.each_remote_package("https://example.org", data_file("repodata/primary.xml", body)) { } }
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
        .to raise_error(Repodata::NotFound, "GET https://example.org/a returned 404")

      allow(http).to receive(:request_get).with("/b").and_yield(Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable"))
      expect { described_class.request("https://example.org/b") { } }
        .to raise_error(Repodata::Error, "GET https://example.org/b returned 503")

      allow(http).to receive(:request_get).with("/c").and_yield(Net::HTTPForbidden.new("1.1", "403", "Forbidden"))
      expect { described_class.request("https://example.org/c") { } }
        .to raise_error(Repodata::NotFound, "GET https://example.org/c returned 403")
    end
  end

  describe ".signing_key" do
    it "returns the key, or nil if the repository has none" do
      stub_download("https://example.org/repo/repodata/repomd.xml.key", "-----BEGIN", " PGP")
      expect(described_class.signing_key("https://example.org/repo")).to eq("-----BEGIN PGP")

      allow(described_class).to receive(:request).and_raise(Repodata::NotFound, "GET x returned 404")
      expect(described_class.signing_key("https://example.org/repo")).to be_nil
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
      stub_download("https://example.org/repo/repodata/repomd.xml", body)

      expect(described_class.repomd("https://example.org/repo")).to have_attributes(
        checksum: Digest::SHA256.hexdigest(body), published_at: Time.at(1_700_000_500).utc,
        files: {
          "primary" => Repodata::DataFile.new(href: "repodata/abc123-primary.xml.zst", checksum_type: "sha512", checksum: "abc123", size: 4242),
          "other" => Repodata::DataFile.new(href: "repodata/ooo-other.xml.gz", checksum_type: "sha256", checksum: "ooo", size: 77)
        }
      )
    end

    it "reads a timestamp in microseconds, as packages.mozilla.org writes it" do
      body = file_fixture("repodata/repomd.xml").read.sub("<timestamp>1700000500<", "<timestamp>1700000500123456<")
      stub_download("https://example.org/repo/repodata/repomd.xml", body)

      expect(described_class.repomd("https://example.org/repo").published_at).to eq(Time.at(1_700_000_500).utc)
    end
  end

  describe ".download" do
    let(:body) { Zlib.gzip(file_fixture("repodata/other.xml").read) }

    def file(checksum) = data_file("repodata/x-other.xml.gz", body, checksum:)

    before { stub_download("https://example.org/repo/repodata/x-other.xml.gz", body[0, 100], body[100..]) }

    it "yields the file, decompressed, when its checksum matches" do
      read = described_class.download("https://example.org/repo", file(Digest::SHA256.hexdigest(body))) { it.read }

      expect(read).to eq(file_fixture("repodata/other.xml").read)
    end

    it "raises before it yields when the checksum does not match" do
      yielded = false

      expect { described_class.download("https://example.org/repo", file("bad")) { yielded = true } }
        .to raise_error(Repodata::Error, "checksum mismatch for https://example.org/repo/repodata/x-other.xml.gz")
      expect(yielded).to be(false)
    end
  end

  def read_fixture(name, &) = file_fixture("repodata/#{name}").open("rb", &)

  describe ".each_changelog" do
    it "yields the changelog of each package" do
      changelogs = read_fixture("other.xml") { described_class.to_enum(:each_changelog, it).to_a }

      expect(changelogs.map { [ it.first, it.last.size ] }).to eq([ [ "p1", 1 ], [ "p2", 3 ], [ "p4", 1 ], [ "p5", 0 ], [ "p6", 1 ], [ "unknown", 1 ] ])
      expect(read_fixture("other.xml") { described_class.each_changelog(it, only: ->(pkgid) { pkgid == "p4" }).map { |pkgid, _| pkgid } }).to eq([ "p4" ])
      expect(changelogs[1].last.second).to eq("author" => "Ann Example <ann@example.org>", "date" => Time.at(1_700_000_400).utc,
        "text" => "- Update to 9.1.2:\n  * Fix a crash")
      expect(changelogs[1].last.pluck("text").map(&:lines).map(&:first)).to eq([ "- Fix the build", "- Update to 9.1.2:\n", "- Update to 9.1.1" ])
    end
  end

  describe ".apps" do
    it "returns the English AppStream data of the first component of each package" do
      apps = read_fixture("appdata.xml") { described_class.apps(it) }

      expect(apps.keys).to eq(%w[vim python3.13-dollar])
      expect(apps["vim"]).to eq(
        "id" => "org.vim.Vim", "name" => "Vim", "summary" => "The ubiquitous text editor",
        "description" => "<p>Vim is a <em>highly</em> configurable text editor.</p><ul><li>Fast</li></ul>",
        "categories" => %w[Utility TextEditor], "keywords" => [ "editor" ],
        "screenshots" => [ "https://example.org/vim.png" ], "icon" => "org.vim.Vim.png"
      )
      expect(apps["python3.13-dollar"]).to eq("id" => "org.example.Dollar", "name" => "Dollar", "icon" => "missing.png")
    end
  end

  describe ".icons" do
    let(:tar) { icons_tar("64x64/vim.png" => "png", "128x128/vim.png" => "large") }

    it "returns the 64 by 64 pixel icons as Base64" do
      expect(described_class.icons(StringIO.new(tar))).to eq("vim.png" => "cG5n")
    end

    it "reads a zstd archive" do
      expect(described_class.icons(described_class.decompress(StringIO.new(Zstd.compress(tar)), "icons.tar.zst"))).to eq("vim.png" => "cG5n")
    end
  end

  describe ".advisories" do
    it "returns each advisory with its references and the binary packages of the catalog" do
      advisories = read_fixture("updateinfo.xml") { described_class.advisories(it) }

      expect(advisories.first).to eq(
        "advisory_id" => "openSUSE-SU-2026:0001-1", "type" => "security", "severity" => "important",
        "title" => "Security update for vim", "description" => "This update for vim fixes a crash.",
        "issued_at" => Time.at(1_700_000_500).utc,
        "references" => [
          { "type" => "cve", "id" => "CVE-2026-0001", "href" => "https://www.suse.com/security/cve/CVE-2026-0001/", "title" => "CVE-2026-0001" },
          { "type" => "bugzilla", "id" => "1200001", "href" => "https://bugzilla.suse.com/show_bug.cgi?id=1200001", "title" => "vim crashes" }
        ],
        "packages" => [ { "name" => "vim", "version" => "9.1.2", "release" => "1.1", "arch" => "x86_64", "epoch" => 0 } ]
      )
      expect(advisories.last).to include("advisory_id" => "openSUSE-2026-2", "severity" => nil, "issued_at" => nil, "references" => [])
    end
  end
end
