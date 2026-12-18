module RepodataHelpers
  # Makes Repodata.request for url answer with these chunks of the body.
  def stub_download(url, *chunks)
    allow(Repodata).to receive(:request).with(url).and_yield(http_response(*chunks))
  end

  # A response that yields these chunks of the body to read_body.
  def http_response(*chunks)
    response = instance_double(Net::HTTPOK)
    chunks.inject(allow(response).to(receive(:read_body))) { |stub, chunk| stub.and_yield(chunk) }
    response
  end

  # A Repodata::DataFile at href, with the size and SHA-256 checksum of body.
  def data_file(href, body, checksum: Digest::SHA256.hexdigest(body))
    Repodata::DataFile.new(href:, checksum_type: "sha256", checksum:, size: body.bytesize)
  end

  # An appdata-icons tar archive with these files: { path => content }.
  def icons_tar(files)
    tar = StringIO.new
    Gem::Package::TarWriter.new(tar) do |writer|
      files.each { |path, content| writer.add_file_simple(path, 0o644, content.bytesize) { it.write(content) } }
    end
    tar.string
  end
end

RSpec.configure { it.include RepodataHelpers }
