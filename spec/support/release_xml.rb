module ReleaseXml
  # A primary.xml with one release package per [version, release, end_of_life],
  # declared as rpm does with product-endoflife().
  def release_xml(*builds, name: "Leap-release")
    packages = builds.map do |version, release, end_of_life|
      <<~XML
        <package type="rpm">
          <name>#{name}</name>
          <arch>x86_64</arch>
          <version epoch="0" ver="#{version}" rel="#{release}"/>
          <summary>Leap</summary>
          <description>Leap</description>
          <time file="1700000000" build="1700000000"/>
          <location href="x86_64/#{name}-#{version}-#{release}.x86_64.rpm"/>
          <format>
            <rpm:license>MIT</rpm:license>
            <rpm:provides>
              <rpm:entry name="product(Leap)" flags="EQ" epoch="0" ver="#{version}" rel="1"/>
              <rpm:entry name="product-endoflife()" flags="EQ" epoch="0" ver="#{end_of_life.gsub("-", "%2D")}"/>
            </rpm:provides>
          </format>
        </package>
      XML
    end
    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <metadata xmlns="http://linux.duke.edu/metadata/common" xmlns:rpm="http://linux.duke.edu/metadata/rpm" packages="#{builds.size}">
      #{packages.join}</metadata>
    XML
  end
end

RSpec.configure { it.include ReleaseXml }
