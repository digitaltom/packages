require "net/http"
require "rubygems/package"
require "zlib"

# Reads the published metadata of an RPM-MD repository: repodata/repomd.xml
# and the files it points to.
module Repodata
  class Error < StandardError; end
  class NotFound < Error; end

  # published_at: when the repository published its primary.xml.
  # files: { type => DataFile } of the metadata files in TYPES that the repository publishes.
  RepomdFile = Data.define(:checksum, :published_at, :files) do
    def primary = files.fetch("primary")
  end
  DataFile = Data.define(:href, :checksum_type, :checksum, :size)

  # primary: packages and builds. other: changelogs.
  # appdata and appdata-icons: AppStream data of applications. updateinfo: advisories.
  TYPES = %w[primary other appdata appdata-icons updateinfo].freeze

  # Source packages, and debug packages, which some repositories such as
  # Packman list with the others. The catalog does not index them.
  SKIPPED_ARCHES = %w[src nosrc].freeze
  DEBUG_PACKAGE = /-debug(info|source)\z/

  module_function

  # Returns the repomd checksum and the metadata files.
  def repomd(base_url)
    body = get("#{base_url}/repodata/repomd.xml")
    doc = Nokogiri::XML(body)
    doc.remove_namespaces!
    primary = doc.at_xpath("/repomd/data[@type='primary']") or raise Error, "no primary data in #{base_url}"
    RepomdFile.new(
      checksum: Digest::SHA256.hexdigest(body),
      published_at: primary.at_xpath("timestamp")&.text&.then { timestamp(it.to_i) },
      files: TYPES.filter_map { |type| doc.at_xpath("/repomd/data[@type='#{type}']")&.then { [ type, data_file(it) ] } }.to_h
    )
  end

  # A time that the repository tool writes. The format uses seconds, but packages.mozilla.org
  # writes microseconds. Seconds stay below 10^11 until the year 5138, so a larger value is in a smaller unit.
  def timestamp(value)
    value /= 1000 while value >= 10**11
    Time.at(value).utc
  end

  # The armored OpenPGP key that signs repomd.xml, or nil if the repository has none.
  def signing_key(base_url)
    get("#{base_url}/repodata/repomd.xml.key")
  rescue NotFound
    nil
  end

  def get(url)
    body = +""
    request(url) { |response| response.read_body { body << it } }
    body
  end

  def data_file(data)
    checksum = data.at_xpath("checksum")
    DataFile.new(href: data.at_xpath("location")["href"], checksum_type: checksum["type"], checksum: checksum.text.strip,
      size: data.at_xpath("size")&.text.to_i)
  end

  # Whether the catalog skips this binary package.
  def skip?(name, arch) = SKIPPED_ARCHES.include?(arch) || name.to_s.match?(DEBUG_PACKAGE)

  # Downloads the primary.xml (a DataFile) of the repository and yields one
  # hash per binary package while the download runs. Calls progress with the
  # number of bytes received so far. Raises Error after the last package if
  # the checksum does not match, so the caller must not write anything before
  # this method returns.
  def each_remote_package(base_url, file, progress: nil, &block)
    reader, writer = IO.pipe
    [ reader, writer ].each(&:binmode)
    downloader = Thread.new do
      received = 0
      verified_download(base_url, file) do |chunk|
        writer.write(chunk)
        progress&.call(received += chunk.bytesize)
      end
    rescue Errno::EPIPE, IOError
      # The parse stopped and closed the reader. Its error is the one to report.
    ensure
      writer.close
    end
    downloader.report_on_exception = false
    begin
      each_package(reader, file.href, &block)
    ensure
      reader.close
      # Raises the error of a failed download or checksum, which also explains a failed parse.
      downloader.join
    end
  end

  # Yields one hash per binary package in the primary.xml that io reads. The
  # extension of name (.gz, .zst or none) gives the compression.
  def each_package(io, name, &block)
    on_package = ->(package) { block.call(package) unless skip?(package[:name], package[:arch]) }
    Nokogiri::XML::SAX::Parser.new(PrimaryHandler.new(on_package)).parse_io(LineFilter.new(decompress(io, name)))
  end

  # Downloads a metadata file (a DataFile) of the repository to a temporary
  # file, and makes sure that its checksum matches repomd.xml. Then yields it,
  # decompressed. The caller writes only data that passed the check.
  def download(base_url, file)
    Tempfile.create("repodata", binmode: true) do |tmp|
      verified_download(base_url, file) { tmp.write(it) }
      tmp.rewind
      yield decompress(tmp, file.href)
    end
  end

  # Yields each chunk of a metadata file. After the last chunk, raises Error
  # if the checksum does not match repomd.xml.
  def verified_download(base_url, file)
    url = "#{base_url}/#{file.href}"
    digest = OpenSSL::Digest.new(file.checksum_type.delete_prefix("sha").then { "SHA#{it}" })
    request(url) { |response| response.read_body { digest << it; yield it } }
    raise Error, "checksum mismatch for #{url}" unless digest.hexdigest == file.checksum
  end

  # Yields [ pkgid, [ { "author", "date", "text" } ] ], newest first, for each package in an
  # other.xml, or only for the pkgids that only accepts. Without a block, returns an Enumerator.
  def each_changelog(io, only: nil)
    return enum_for(__method__, io, only:) unless block_given?

    each_element(io, "package", only: only && ->(node) { only.call(node.attribute("pkgid")) }) do |package|
      entries = package.xpath("changelog").map { { "author" => it["author"], "date" => Time.at(it["date"].to_i).utc, "text" => it.text } }
      # other.xml lists the entries oldest first. Entries of one day keep their order reversed, because sort_by is not stable.
      yield package["pkgid"], entries.each_with_index.sort_by { |entry, i| [ -entry["date"].to_i, -i ] }.map(&:first)
    end
  end

  # { RPM name => app } of an AppStream appdata.xml, from the first component
  # of each package. Only the English texts. description is HTML, with p, ul,
  # ol, li, em and code. icon is a file name in appdata-icons.
  def apps(io)
    each_element(io, "component").each_with_object({}) do |component, apps|
      name = component.at_xpath("pkgname")&.text or next
      apps[name] ||= {
        "id" => component.at_xpath("id")&.text,
        "name" => component.at_xpath("name[not(@lang)]")&.text,
        "summary" => component.at_xpath("summary[not(@lang)]")&.text,
        "description" => component.at_xpath("description[not(@lang)]")&.inner_html(save_with: 0)&.strip,
        "categories" => component.xpath("categories/category").map(&:text),
        "keywords" => component.xpath("keywords/keyword[not(@lang)]").map(&:text),
        "screenshots" => component.xpath("screenshots/screenshot/image[@type='source']").map(&:text),
        "icon" => component.at_xpath("icon[@type='cached'][@width='64']")&.text
      }.compact_blank
    end
  end

  # { file name => Base64 PNG } of the 64 by 64 pixel icons in an appdata-icons archive.
  def icons(io)
    Gem::Package::TarReader.new(io).each_with_object({}) do |entry, icons|
      size, name = entry.full_name.split("/", 2)
      icons[name] = [ entry.read ].pack("m0") if size == "64x64" && entry.file?
    end
  end

  # The advisories in an updateinfo.xml, as hashes for the Advisory collection,
  # each with the binary packages of the catalog that it released.
  def advisories(io)
    each_element(io, "update").map do |update|
      {
        "advisory_id" => update.at_xpath("id").text,
        "type" => update["type"],
        "severity" => update.at_xpath("severity")&.text.presence,
        "title" => update.at_xpath("title")&.text,
        "description" => update.at_xpath("description")&.text&.strip,
        "issued_at" => Integer(update.at_xpath("issued/@date")&.value.to_s, exception: false)&.then { timestamp(it) },
        "references" => update.xpath("references/reference").map { it.to_h.slice("type", "id", "href", "title") },
        "packages" => update.xpath("pkglist/collection/package").filter_map do |package|
          next if skip?(package["name"], package["arch"])

          package.to_h.slice("name", "version", "release", "arch").merge("epoch" => package["epoch"].to_i)
        end
      }
    end
  end

  # Yields each element with this name in the XML that io reads, parsed,
  # without namespaces. Only one element is in memory at a time. With only,
  # it skips the elements whose reader node only rejects, before it parses
  # them. Without a block, returns an Enumerator.
  def each_element(io, name, only: nil)
    return enum_for(__method__, io, name, only:) unless block_given?

    Nokogiri::XML::Reader(io).each do |node|
      next unless node.name == name && node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT
      next if only && !only.call(node)

      yield Nokogiri::XML(node.outer_xml).tap(&:remove_namespaces!).root
    end
  end

  # The extension of name (.gz, .zst or none) gives the compression.
  def decompress(io, name)
    case name.to_s
    when /\.gz\z/ then Zlib::GzipReader.new(io)
    when /\.zst\z/ then ZstdReader.new(io)
    else io
    end
  end

  # SAX handler for primary.xml. It builds no XML tree, so the long provides
  # and requires lists of packages such as the kernel stay cheap.
  class PrimaryHandler < Nokogiri::XML::SAX::Document
    TEXT = %w[name arch summary description url license group vendor sourcerpm checksum].freeze
    # The keys in the package hash that differ from the element name.
    KEYS = { "sourcerpm" => :source_rpm }.freeze
    # Elements that can be empty. Their key is nil then.
    OPTIONAL = %w[url group vendor sourcerpm].freeze

    def initialize(on_package)
      super()
      @on_package = on_package
    end

    def start_element_namespace(name, attrs = [], _prefix = nil, _uri = nil, _ns = [])
      values = attrs.to_h { [ it.localname, it.value ] }
      case name
      when "package" then @package = {}
      when "version" then @package.merge!(epoch: values["epoch"].to_i, version: values["ver"], release: values["rel"])
      when "time" then @package[:build_time] = values["build"].to_i
      when "location" then @package[:location] = values["href"] if @package
      when "entry" then read_end_of_life(values) if @package
      when "size" then @package.merge!(package_size: values["package"].to_i, installed_size: values["installed"].to_i)
      # primary.xml also lists the directories of the files, which the catalog skips.
      when "file" then @text = +"" unless values["type"] == "dir"
      when *TEXT
        @package[:checksum_type] = values["type"] if name == "checksum"
        @text = +"" if @package && !@package.key?(key(name))
      end
    end

    # primary.xml lists the files below every bin directory, such as the
    # 4,000 files below /usr/lib/trento/lib of trento-web. The catalog keeps
    # only the files in /etc and in PackageSearch::BIN_DIRS, so that a
    # package stays below the document size limit of MongoDB (16 MB).
    def catalog_file?(path) = path.start_with?("/etc/") || PackageSearch::BIN_DIRS.include?(File.dirname(path))

    def characters(string)
      @text << string if @text
    end
    alias_method :cdata_block, :characters

    def end_element_namespace(name, _prefix = nil, _uri = nil)
      if @text && name == "file"
        (@package[:files] ||= []) << @text if catalog_file?(@text)
        @text = nil
      elsif @text && TEXT.include?(name)
        value = OPTIONAL.include?(name) ? @text.presence : @text
        # rpm sets the group Unspecified when the spec file has none.
        @package[key(name)] = name == "group" && value == "Unspecified" ? nil : value
        @text = nil
      elsif name == "package"
        @on_package.call(@package)
        @package = nil
      end
    end

    def error(message)
      raise Error, "invalid primary.xml: #{message}"
    end

    private

    def key(name) = KEYS.fetch(name) { name.to_sym }

    # A release package provides product-endoflife() = 2026%2D04%2D30, the
    # end of support of its product.
    def read_end_of_life(values)
      return unless values["name"] == "product-endoflife()"

      date = URI.decode_www_form_component(values["ver"].to_s)
      @package[:end_of_life] = date if date.match?(/\A\d{4}-\d{2}-\d{2}\z/)
    end
  end

  # Decompresses a zstd stream. It reads as an IO does: at most length bytes,
  # and nil at the end of the data. Zstd::StreamReader raises there instead.
  # pos and eof? are for the tar reader.
  class ZstdReader
    attr_reader :pos

    def initialize(io)
      @io = io
      @stream = Zstd::StreamingDecompress.new
      @buffer = "".b
      @pos = 0
    end

    def read(length, outbuf = nil)
      @buffer << @stream.decompress(@io.read(length)) while @buffer.bytesize < length && !@io.eof?
      return nil if @buffer.empty?

      chunk = @buffer.byteslice(0, length)
      @buffer = @buffer.byteslice(chunk.bytesize..)
      @pos += chunk.bytesize
      outbuf ? outbuf.replace(chunk) : chunk
    end

    def eof? = @buffer.empty? && @io.eof?
  end

  # Drops the lines of primary.xml that hold only one dependency (<rpm:entry/>),
  # except the product-endoflife() of release packages. The catalog does not
  # use the dependencies, and they are nearly all of the elements, which
  # Nokogiri hands to Ruby one by one. Without them the parse takes about a
  # sixth of the time. A line that holds anything else stays, so a file
  # without line breaks parses the same, only slower.
  class LineFilter
    SKIPPED = %r{^[ \t]*<rpm:entry (?!name="product-endoflife\(\)")[^<\n]*/>[ \t]*\n}n
    CHUNK = 1 << 20

    def initialize(io)
      @io = io
      @buffer = "".b
      @offset = 0
      @partial = "".b
    end

    def read(length, outbuf = nil)
      fill while @partial && @buffer.bytesize - @offset < length
      return nil if @offset >= @buffer.bytesize

      chunk = @buffer.byteslice(@offset, length)
      @offset += chunk.bytesize
      outbuf ? outbuf.replace(chunk) : chunk
    end

    private

    # Adds the complete lines of the next chunk to the buffer, without the
    # dropped lines. The last line can be incomplete, so it waits for the next chunk.
    def fill
      @buffer = @buffer.byteslice(@offset..)
      @offset = 0
      data = @io.read(CHUNK)
      if data.nil?
        @buffer << @partial
        @partial = nil
        return
      end

      @partial << data.force_encoding(Encoding::BINARY)
      cut = @partial.rindex("\n") or return
      @buffer << @partial.byteslice(0, cut + 1).gsub(SKIPPED, "")
      @partial = @partial.byteslice((cut + 1)..)
    end
  end

  # True if url exists, false if the server answers 404. Raises on any other
  # answer, so that a server failure does not look like a missing file.
  def exist?(url)
    uri = URI(url)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 15, read_timeout: 30) do |http|
      http.request_head(uri.request_uri)
    end
    return true if response.is_a?(Net::HTTPSuccess)
    return false if response.is_a?(Net::HTTPNotFound)

    raise Error, "HEAD #{url} returned #{response.code}"
  end

  def request(url, &block)
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 15, read_timeout: 120) do |http|
      http.request_get(uri.request_uri) do |response|
        # Servers on S3, such as repo.plex.tv, answer 403 for a missing file.
        raise NotFound, "GET #{url} returned #{response.code}" if response.is_a?(Net::HTTPNotFound) || response.is_a?(Net::HTTPForbidden)
        raise Error, "GET #{url} returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)
        block.call(response)
      end
    end
  end
end
