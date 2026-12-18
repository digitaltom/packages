require "net/http"
require "zlib"

# Reads the published metadata of an RPM-MD repository: repodata/repomd.xml
# and the primary.xml file it points to.
module Repodata
  class Error < StandardError; end

  # published_at: when the repository published this primary.xml.
  RepomdFile = Data.define(:checksum, :primary_href, :primary_checksum_type, :primary_checksum, :primary_size, :published_at)

  SKIPPED_ARCHES = %w[src nosrc].freeze

  module_function

  # Returns the repomd checksum and the location of primary.xml.
  def repomd(base_url)
    body = +""
    request("#{base_url}/repodata/repomd.xml") { |response| response.read_body { body << it } }
    doc = Nokogiri::XML(body)
    doc.remove_namespaces!
    data = doc.at_xpath("/repomd/data[@type='primary']") or raise Error, "no primary data in #{base_url}"
    checksum = data.at_xpath("checksum")
    RepomdFile.new(
      checksum: Digest::SHA256.hexdigest(body),
      primary_href: data.at_xpath("location")["href"],
      primary_checksum_type: checksum["type"],
      primary_checksum: checksum.text.strip,
      primary_size: data.at_xpath("size")&.text.to_i,
      published_at: data.at_xpath("timestamp")&.text&.then { Time.at(it.to_i).utc }
    )
  end

  # Downloads a primary.xml file and yields one hash per binary package while
  # the download runs. Calls progress with the number of bytes received so far.
  # Raises Error after the last package if the checksum does not match, so the
  # caller must not write anything before this method returns.
  def each_remote_package(url, checksum_type:, checksum:, progress: nil, &block)
    digest = OpenSSL::Digest.new(checksum_type.delete_prefix("sha").then { "SHA#{it}" })
    reader, writer = IO.pipe
    [ reader, writer ].each(&:binmode)
    downloader = Thread.new do
      received = 0
      request(url) do |response|
        response.read_body do |chunk|
          digest << chunk
          writer.write(chunk)
          progress&.call(received += chunk.bytesize)
        end
      end
    rescue Errno::EPIPE, IOError
      # The parse stopped and closed the reader. Its error is the one to report.
    ensure
      writer.close
    end
    downloader.report_on_exception = false
    begin
      each_package(reader, url, &block)
    ensure
      reader.close
      # Raises the error of a failed download, which also explains a failed parse.
      downloader.join
    end
    raise Error, "checksum mismatch for #{url}" unless digest.hexdigest == checksum
  end

  # Yields one hash per binary package in the primary.xml that io reads. The
  # extension of name (.gz, .zst or none) gives the compression.
  def each_package(io, name, &block)
    io = case name.to_s
    when /\.gz\z/ then Zlib::GzipReader.new(io)
    when /\.zst\z/ then ZstdReader.new(io)
    else io
    end
    on_package = ->(package) { block.call(package) unless SKIPPED_ARCHES.include?(package[:arch]) }
    Nokogiri::XML::SAX::Parser.new(PrimaryHandler.new(on_package)).parse_io(LineFilter.new(io))
  end

  # SAX handler for primary.xml. It builds no XML tree, so the long provides
  # and requires lists of packages such as the kernel stay cheap.
  class PrimaryHandler < Nokogiri::XML::SAX::Document
    TEXT = %w[name arch summary description url license].freeze

    def initialize(on_package)
      super()
      @on_package = on_package
    end

    def start_element_namespace(name, attrs = [], _prefix = nil, _uri = nil, _ns = [])
      case name
      when "package" then @package = {}
      when "version"
        values = attrs.to_h { [ it.localname, it.value ] }
        @package.merge!(epoch: values["epoch"].to_i, version: values["ver"], release: values["rel"])
      when "time" then @package[:build_time] = attrs.find { it.localname == "build" }&.value.to_i
      when "location" then @package[:location] = attrs.find { it.localname == "href" }&.value if @package
      when "entry" then read_end_of_life(attrs) if @package
      when *TEXT then @text = +"" if @package && !@package.key?(name.to_sym)
      end
    end

    def characters(string)
      @text << string if @text
    end
    alias_method :cdata_block, :characters

    def end_element_namespace(name, _prefix = nil, _uri = nil)
      if @text && TEXT.include?(name)
        @package[name.to_sym] = name == "url" ? @text.presence : @text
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

    # A release package provides product-endoflife() = 2026%2D04%2D30, the
    # end of support of its product.
    def read_end_of_life(attrs)
      values = attrs.to_h { [ it.localname, it.value ] }
      return unless values["name"] == "product-endoflife()"

      date = URI.decode_www_form_component(values["ver"].to_s)
      @package[:end_of_life] = date if date.match?(/\A\d{4}-\d{2}-\d{2}\z/)
    end
  end

  # Decompresses each chunk that LineFilter reads. A chunk can decompress to
  # an empty string before the end of the data. LineFilter reads on until nil.
  # Zstd::StreamReader raises at the end of the data instead of returning nil.
  class ZstdReader
    def initialize(io)
      @io = io
      @stream = Zstd::StreamingDecompress.new
    end

    def read(length, _outbuf = nil) = @io.eof? ? nil : @stream.decompress(@io.read(length))
  end

  # Drops the lines of primary.xml that hold only one dependency (<rpm:entry/>)
  # or one file (<file>), except the product-endoflife() of release packages. The catalog uses neither, and they are nearly all of
  # the elements, which Nokogiri hands to Ruby one by one. Without them the
  # parse takes about a sixth of the time. A line that holds anything else
  # stays, so a file without line breaks parses the same, only slower.
  class LineFilter
    SKIPPED = %r{^[ \t]*(?:<rpm:entry (?!name="product-endoflife\(\)")[^<\n]*/>|<file(?: [^<>\n]*)?>[^<\n]*</file>)[ \t]*\n}n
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
        raise Error, "GET #{url} returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)
        block.call(response)
      end
    end
  end
end
